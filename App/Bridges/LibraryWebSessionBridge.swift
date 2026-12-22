import Foundation
import os
import UIKit
import VAUCore
import VAUStorage
import WebKit

/// Obtains a NextAuth session cookie for production library.vau.edu.vn via production Keycloak SSO.
/// Uses a pure-HTTP URLSession fast path (~350ms, zero WebView overhead) with Keychain persistence
/// and falls back to a minimal hidden WKWebView only if Keycloak presents a non-standard challenge.
@MainActor
final class LibraryWebSessionBridge: NSObject, WKNavigationDelegate {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LibraryWebSessionBridge"
    )
    private static let webViewFallbackTimeout: Duration = .seconds(35)
    private static let cookieKeychainService = "com.vinhkhang.vau.edu.library-web-cookie"

    private let environment: AppEnvironment
    private let sessionVault: SessionVault
    private let keychainBackend: any KeychainBackend

    private var cachedCookieHeader: String?
    private var cachedUsername: String?
    private var inFlightTask: Task<String?, Error>?

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<String?, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var credentials: ExternalWebCredentials?
    private var hasTriggeredKeycloakSignIn = false
    private var hasSubmittedKeycloakForm = false

    init(
        environment: AppEnvironment = .production,
        sessionVault: SessionVault,
        keychainBackend: any KeychainBackend = SecurityKeychainBackend()
    ) {
        self.environment = environment
        self.sessionVault = sessionVault
        self.keychainBackend = keychainBackend
    }

    func acquireCookieHeader(forceRefresh: Bool) async throws -> String? {
        guard let stored = try? sessionVault.loadExternalWebCredentials(),
              !stored.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !stored.password.isEmpty
        else {
            Self.logger.warning("Cannot establish library.vau.edu.vn session: missing stored SSO credentials")
            throw AuthError.sessionExpired("Vui lòng đăng xuất và đăng nhập lại bằng mật khẩu để mở tài liệu Thư viện số")
        }

        let normalizedUser = stored.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if !forceRefresh {
            if cachedUsername == normalizedUser,
               let cachedCookieHeader,
               !cachedCookieHeader.isEmpty
            {
                return cachedCookieHeader
            }
            if let persisted = loadPersistedCookie(forUsername: normalizedUser) {
                cachedCookieHeader = persisted
                cachedUsername = normalizedUser
                return persisted
            }
        } else {
            cachedCookieHeader = nil
            cachedUsername = nil
            clearPersistedCookie(forUsername: normalizedUser)
        }

        if let existing = inFlightTask {
            return try await existing.value
        }

        let task = Task<String?, Error> { @MainActor in
            defer { self.inFlightTask = nil }
            let header = try await self.performLibrarySignIn(credentials: stored)
            if let header, !header.isEmpty {
                self.cachedCookieHeader = header
                self.cachedUsername = normalizedUser
                self.savePersistedCookie(header, forUsername: normalizedUser)
            }
            return header
        }
        inFlightTask = task
        return try await task.value
    }

    func clearCachedSession() {
        cachedCookieHeader = nil
        cachedUsername = nil
        try? keychainBackend.deleteAll(service: Self.cookieKeychainService)
        inFlightTask?.cancel()
        inFlightTask = nil
        finishWebView(with: .success(nil))
    }

    private func performLibrarySignIn(credentials: ExternalWebCredentials) async throws -> String? {
        let libraryBaseURL = environment.libraryWebBaseURL
        let ssoIssuerURL = environment.ssoIssuer

        // Fast path: pure HTTP NextAuth + Keycloak form exchange (~350ms, no HTML/JS/CSS subresources).
        do {
            let cookieHeader = try await DirectLibrarySSOClient.signIn(
                credentials: credentials,
                libraryBaseURL: libraryBaseURL,
                ssoIssuerURL: ssoIssuerURL
            )
            Self.logger.notice("Established production library.vau.edu.vn SSO session via direct HTTP")
            return cookieHeader
        } catch let authError as AuthError {
            if case .invalidCredentials = authError {
                throw authError
            }
            Self.logger.notice("Direct HTTP library SSO fell back to WKWebView: \(authError.localizedDescription, privacy: .public)")
        } catch {
            if Task.isCancelled { throw error }
            Self.logger.notice("Direct HTTP library SSO fell back to WKWebView: \(error.localizedDescription, privacy: .public)")
        }

        return try await performWebViewFallbackSignIn(credentials: credentials)
    }

    // MARK: - Keychain Cookie Persistence

    private func loadPersistedCookie(forUsername username: String) -> String? {
        guard let data = try? keychainBackend.read(service: Self.cookieKeychainService, account: username),
              let cookie = String(data: data, encoding: .utf8),
              !cookie.isEmpty,
              cookie.lowercased().contains("session-token")
        else {
            return nil
        }
        return cookie
    }

    private func savePersistedCookie(_ cookie: String, forUsername username: String) {
        guard let data = cookie.data(using: .utf8) else { return }
        try? keychainBackend.write(
            data,
            service: Self.cookieKeychainService,
            account: username,
            protection: .standardAfterFirstUnlock
        )
    }

    private func clearPersistedCookie(forUsername username: String) {
        try? keychainBackend.delete(service: Self.cookieKeychainService, account: username)
    }

    // MARK: - Minimal WKWebView Fallback

    private func performWebViewFallbackSignIn(credentials: ExternalWebCredentials) async throws -> String? {
        self.credentials = credentials
        hasTriggeredKeycloakSignIn = false
        hasSubmittedKeycloakForm = false

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            startWebViewFlow()
        }
    }

    private func startWebViewFlow() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let view = WKWebView(
            frame: CGRect(x: -10, y: -10, width: 1, height: 1),
            configuration: config
        )
        view.navigationDelegate = self
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        attachHidden(view)
        self.webView = view

        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: Self.webViewFallbackTimeout)
            guard !Task.isCancelled else { return }
            self?.finishWebView(with: .failure(AuthError.networkError("Không thể kết nối SSO Thư viện số (hết thời gian chờ)")))
        }

        // Load lightweight /api/auth/csrf origin page instead of the heavy Next.js homepage.
        let bootstrapURL = environment.libraryWebBaseURL.appending(path: "api/auth/csrf")
        let request = URLRequest(
            url: bootstrapURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 20
        )
        view.load(request)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else {
            return .cancel
        }
        if navigationAction.targetFrame?.isMainFrame ?? true {
            guard isAllowedMainFrameURL(url) else {
                Self.logger.warning("Blocked unexpected library SSO host: \(url.host ?? "unknown", privacy: .public)")
                return .cancel
            }
        }
        return .allow
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        if hasSubmittedKeycloakForm,
           let url = navigationResponse.response.url,
           url.host?.lowercased() == environment.libraryWebBaseURL.host?.lowercased()
        {
            if let cookieHeader = await extractLibrarySessionCookieHeader(from: webView) {
                Self.logger.notice("Established production library.vau.edu.vn SSO session on response")
                finishWebView(with: .success(cookieHeader))
                return .cancel
            }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard continuation != nil, let currentURL = webView.url else { return }
        Task {
            await handleLoadedPage(currentURL, in: webView)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    private func handleLoadedPage(_ url: URL, in webView: WKWebView) async {
        guard continuation != nil else { return }
        let host = url.host?.lowercased() ?? ""
        let libraryHost = environment.libraryWebBaseURL.host?.lowercased() ?? "library.vau.edu.vn"
        let ssoHost = environment.ssoIssuer.host?.lowercased() ?? "sso.vau.edu.vn"

        if host == libraryHost {
            if let cookieHeader = await extractLibrarySessionCookieHeader(from: webView) {
                Self.logger.notice("Established production library.vau.edu.vn SSO session")
                finishWebView(with: .success(cookieHeader))
                return
            }

            if !hasTriggeredKeycloakSignIn {
                hasTriggeredKeycloakSignIn = true
                await triggerNextAuthKeycloakSignIn(in: webView)
            } else if hasSubmittedKeycloakForm {
                for _ in 0..<4 {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard continuation != nil else { return }
                    if let cookieHeader = await extractLibrarySessionCookieHeader(from: webView) {
                        Self.logger.notice("Established production library.vau.edu.vn SSO session")
                        finishWebView(with: .success(cookieHeader))
                        return
                    }
                }
                finishWebView(with: .failure(AuthError.networkError("Không tạo được phiên đăng nhập Thư viện số")))
            }
            return
        }

        if host == ssoHost {
            await inspectOrSubmitKeycloakForm(in: webView)
        }
    }

    private func triggerNextAuthKeycloakSignIn(in webView: WKWebView) async {
        // Redirect back to the tiny JSON /api/auth/session endpoint instead of the full homepage.
        let callbackURL = environment.libraryWebBaseURL.appending(path: "api/auth/session").absoluteString
        let functionBody = """
        const resp = await fetch('/api/auth/csrf', { credentials: 'include' });
        if (!resp.ok) {
            return 'csrf_http_' + resp.status;
        }
        const data = await resp.json();
        if (!data || !data.csrfToken) {
            return 'missing_csrf_token';
        }
        const form = document.createElement('form');
        form.method = 'POST';
        form.action = '/api/auth/signin/keycloak';
        const fields = [
            ['csrfToken', data.csrfToken],
            ['callbackUrl', callbackUrl]
        ];
        for (const [name, value] of fields) {
            const input = document.createElement('input');
            input.type = 'hidden';
            input.name = name;
            input.value = value;
            form.appendChild(input);
        }
        document.body.appendChild(form);
        setTimeout(() => { form.submit(); }, 0);
        return 'submitted';
        """

        do {
            let result = try await webView.callAsyncJavaScript(
                functionBody,
                arguments: ["callbackUrl": callbackURL],
                in: nil,
                contentWorld: .page
            ) as? String
            if result != "submitted" {
                let reason = result ?? "unknown"
                Self.logger.warning("Library NextAuth CSRF trigger returned unexpected status: \(reason, privacy: .public)")
                finishWebView(with: .failure(AuthError.networkError("Không khởi tạo được phiên đăng nhập Thư viện số (\(reason))")))
            }
        } catch {
            Self.logger.warning("Library NextAuth CSRF trigger failed: \(error.localizedDescription, privacy: .public)")
            finishWebView(with: .failure(AuthError.networkError(error.localizedDescription)))
        }
    }

    private func inspectOrSubmitKeycloakForm(in webView: WKWebView) async {
        guard continuation != nil, let credentials else { return }

        let probeScript = """
        (() => {
            const feedbackNode = document.querySelector('.kc-feedback-text, #input-error, .alert-error, .pf-v5-c-alert__title');
            const feedback = feedbackNode ? (feedbackNode.innerText || feedbackNode.textContent || '').trim() : '';
            const hasForm = Boolean(document.querySelector('#username') && document.querySelector('#password'));
            return JSON.stringify({ hasForm, feedback });
        })();
        """

        do {
            let raw = try await webView.evaluateJavaScript(probeScript) as? String ?? "{}"
            let obj = (try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]) ?? [:]
            let feedback = obj["feedback"] as? String ?? ""
            let hasForm = obj["hasForm"] as? Bool ?? false

            if !feedback.isEmpty {
                finishWebView(with: .failure(AuthError.invalidCredentials))
                return
            }

            if hasForm {
                if hasSubmittedKeycloakForm {
                    finishWebView(with: .failure(AuthError.invalidCredentials))
                    return
                }
                hasSubmittedKeycloakForm = true
                guard let encoded = try? JSONSerialization.data(withJSONObject: [credentials.username, credentials.password]),
                      let jsonArray = String(data: encoded, encoding: .utf8)
                else {
                    finishWebView(with: .failure(AuthError.ssoConfigurationError("Failed to encode credentials")))
                    return
                }

                let submitScript = """
                (() => {
                    const creds = \(jsonArray);
                    const userField = document.querySelector('#username');
                    const passField = document.querySelector('#password');
                    if (!userField || !passField) { return false; }
                    userField.value = creds[0];
                    userField.dispatchEvent(new Event('input', { bubbles: true }));
                    userField.dispatchEvent(new Event('change', { bubbles: true }));
                    passField.value = creds[1];
                    passField.dispatchEvent(new Event('input', { bubbles: true }));
                    passField.dispatchEvent(new Event('change', { bubbles: true }));
                    const loginButton = document.querySelector('#kc-login');
                    if (loginButton) { loginButton.click(); return true; }
                    const form = document.querySelector('#kc-form-login') || userField.form;
                    if (form) { form.submit(); return true; }
                    return false;
                })();
                """
                _ = try await webView.evaluateJavaScript(submitScript)
            }
        } catch {
            Self.logger.warning("Library Keycloak form probe failed: \(error.localizedDescription, privacy: .public)")
            if hasSubmittedKeycloakForm {
                finishWebView(with: .failure(AuthError.networkError(error.localizedDescription)))
            }
        }
    }

    private func extractLibrarySessionCookieHeader(from webView: WKWebView) async -> String? {
        let libraryHost = environment.libraryWebBaseURL.host?.lowercased() ?? "library.vau.edu.vn"
        let allCookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let matching = allCookies.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return domain == libraryHost || libraryHost.hasSuffix(".\(domain)")
        }
        guard matching.contains(where: { $0.name.lowercased().contains("session-token") }) else {
            return nil
        }
        let header = matching
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        return header.isEmpty ? nil : header
    }

    private func isAllowedMainFrameURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else {
            return false
        }
        let allowedHosts = Set([
            environment.libraryWebBaseURL.host?.lowercased(),
            environment.ssoIssuer.host?.lowercased(),
        ].compactMap { $0 })
        return allowedHosts.contains(host)
    }

    private func handleNavigationError(_ error: Error) {
        guard continuation != nil else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }
        Self.logger.error("Library SSO WebView failed: \(error.localizedDescription, privacy: .public)")
        finishWebView(with: .failure(AuthError.networkError(error.localizedDescription)))
    }

    private func attachHidden(_ view: WKWebView) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        window?.addSubview(view)
    }

    private func finishWebView(with result: Result<String?, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil

        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.removeFromSuperview()
            self.webView = nil
        }

        credentials = nil

        guard let pending = continuation else { return }
        continuation = nil
        pending.resume(with: result)
    }
}

/// Pure-HTTP NextAuth + Keycloak form exchange executed off the main thread without WKWebView.
private nonisolated enum DirectLibrarySSOClient {
    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let formUnreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    nonisolated static func signIn(
        credentials: ExternalWebCredentials,
        libraryBaseURL: URL,
        ssoIssuerURL: URL
    ) async throws -> String {
        let libraryHost = libraryBaseURL.host?.lowercased() ?? "library.vau.edu.vn"
        let ssoHost = ssoIssuerURL.host?.lowercased() ?? "sso.vau.edu.vn"
        let allowedHosts: Set<String> = [libraryHost, ssoHost]

        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25

        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        guard let cookieStorage = session.configuration.httpCookieStorage else {
            throw AuthError.networkError("Missing ephemeral cookie storage")
        }

        // 1. Fetch NextAuth CSRF token + __Host-next-auth.csrf-token cookie.
        let csrfURL = libraryBaseURL.appending(path: "api/auth/csrf")
        var csrfReq = URLRequest(url: csrfURL)
        csrfReq.httpMethod = "GET"
        csrfReq.setValue("application/json", forHTTPHeaderField: "Accept")
        let (csrfData, csrfRawResp) = try await session.data(for: csrfReq)
        guard let csrfResp = csrfRawResp as? HTTPURLResponse,
              (200..<300).contains(csrfResp.statusCode),
              let csrfObj = try? JSONSerialization.jsonObject(with: csrfData) as? [String: Any],
              let csrfToken = csrfObj["csrfToken"] as? String,
              !csrfToken.isEmpty
        else {
            throw AuthError.networkError("NextAuth CSRF endpoint failed")
        }

        // 2. Initiate Keycloak OAuth PKCE redirect via NextAuth.
        let signinURL = libraryBaseURL.appending(path: "api/auth/signin/keycloak")
        let callbackTarget = libraryBaseURL.appending(path: "api/auth/session").absoluteString
        var signinReq = URLRequest(url: signinURL)
        signinReq.httpMethod = "POST"
        signinReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        signinReq.setValue(libraryBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
        signinReq.httpBody = formEncoded([
            ("csrfToken", csrfToken),
            ("callbackUrl", callbackTarget),
        ])
        let (_, signinRawResp) = try await session.data(for: signinReq)
        guard let signinResp = signinRawResp as? HTTPURLResponse,
              (300..<400).contains(signinResp.statusCode),
              let authLocation = resolvedRedirectURL(from: signinResp, baseURL: signinURL, allowedHosts: allowedHosts)
        else {
            throw AuthError.networkError("NextAuth did not redirect to Keycloak")
        }

        // 3. Follow allowed hops to retrieve the Keycloak HTML login form.
        var currentURL = authLocation
        var formHTML = ""
        for _ in 0..<5 {
            var getReq = URLRequest(url: currentURL)
            getReq.httpMethod = "GET"
            getReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let (data, rawResp) = try await session.data(for: getReq)
            guard let httpResp = rawResp as? HTTPURLResponse else {
                throw AuthError.networkError("Non-HTTP Keycloak response")
            }

            if let existing = buildSessionCookieHeader(from: cookieStorage, libraryHost: libraryHost) {
                return existing
            }
            if (300..<400).contains(httpResp.statusCode),
               let next = resolvedRedirectURL(from: httpResp, baseURL: currentURL, allowedHosts: allowedHosts)
            {
                currentURL = next
                continue
            }
            formHTML = String(data: data, encoding: .utf8) ?? ""
            break
        }

        guard let actionURL = extractKeycloakFormAction(from: formHTML, baseURL: currentURL),
              let actionHost = actionURL.host?.lowercased(),
              allowedHosts.contains(actionHost)
        else {
            throw AuthError.networkError("Keycloak login form action not found")
        }

        // 4. Submit Keycloak username/password directly.
        var submitReq = URLRequest(url: actionURL)
        submitReq.httpMethod = "POST"
        submitReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        submitReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        submitReq.httpBody = formEncoded([
            ("username", credentials.username),
            ("password", credentials.password),
            ("credentialId", ""),
        ])
        let (submitData, submitRawResp) = try await session.data(for: submitReq)
        guard let submitResp = submitRawResp as? HTTPURLResponse else {
            throw AuthError.networkError("Non-HTTP Keycloak submit response")
        }

        if (200..<300).contains(submitResp.statusCode) {
            let html = String(data: submitData, encoding: .utf8) ?? ""
            if html.contains("input-error") || html.contains("kc-feedback-text") || html.contains("alert-error") {
                throw AuthError.invalidCredentials
            }
            throw AuthError.networkError("Keycloak returned interactive page instead of redirect")
        }

        guard (300..<400).contains(submitResp.statusCode),
              var callbackURL = resolvedRedirectURL(from: submitResp, baseURL: actionURL, allowedHosts: allowedHosts)
        else {
            throw AuthError.networkError("Keycloak did not issue callback redirect")
        }

        // 5. Follow callback redirect to library.vau.edu.vn/api/auth/callback/keycloak and collect session cookies.
        for _ in 0..<5 {
            var cbReq = URLRequest(url: callbackURL)
            cbReq.httpMethod = "GET"
            cbReq.setValue("application/json,text/html", forHTTPHeaderField: "Accept")
            let (_, cbRawResp) = try await session.data(for: cbReq)
            guard let cbResp = cbRawResp as? HTTPURLResponse else {
                throw AuthError.networkError("Non-HTTP callback response")
            }

            if let header = buildSessionCookieHeader(from: cookieStorage, libraryHost: libraryHost) {
                return header
            }
            if (300..<400).contains(cbResp.statusCode),
               let next = resolvedRedirectURL(from: cbResp, baseURL: callbackURL, allowedHosts: allowedHosts)
            {
                callbackURL = next
                continue
            }
            break
        }

        if let header = buildSessionCookieHeader(from: cookieStorage, libraryHost: libraryHost) {
            return header
        }
        throw AuthError.networkError("NextAuth callback did not set session cookie")
    }

    private nonisolated static func buildSessionCookieHeader(
        from storage: HTTPCookieStorage,
        libraryHost: String
    ) -> String? {
        let allCookies = storage.cookies ?? []
        let matching = allCookies.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return domain == libraryHost || libraryHost.hasSuffix(".\(domain)")
        }
        guard matching.contains(where: { $0.name.lowercased().contains("session-token") }) else {
            return nil
        }
        let header = matching
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        return header.isEmpty ? nil : header
    }

    private nonisolated static func resolvedRedirectURL(
        from response: HTTPURLResponse,
        baseURL: URL,
        allowedHosts: Set<String>
    ) -> URL? {
        guard let location = response.value(forHTTPHeaderField: "Location"),
              let resolved = URL(string: location, relativeTo: baseURL)?.absoluteURL,
              resolved.scheme?.lowercased() == "https",
              let host = resolved.host?.lowercased(),
              allowedHosts.contains(host)
        else {
            return nil
        }
        return resolved
    }

    private nonisolated static func extractKeycloakFormAction(from html: String, baseURL: URL) -> URL? {
        let formPattern = #/<form[^>]*id=["']kc-form-login["'][^>]*>/#.ignoresCase()
        guard let formMatch = html.firstMatch(of: formPattern) else {
            return nil
        }
        let formTag = String(formMatch.0)
        let actionPattern = #/action=["']([^"']+)["']/#.ignoresCase()
        guard let actionMatch = formTag.firstMatch(of: actionPattern) else {
            return nil
        }
        let rawAction = String(actionMatch.output.1)
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(string: rawAction, relativeTo: baseURL)?.absoluteURL
    }

    private nonisolated static func formEncoded(_ pairs: [(String, String)]) -> Data {
        let body = pairs
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: formUnreserved) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: formUnreserved) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }
}
