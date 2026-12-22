import Foundation
import os
import UIKit
import VAUCore
import VAUStorage
import WebKit

/// Obtains a NextAuth session cookie for production library.vau.edu.vn via production Keycloak SSO.
@MainActor
final class LibraryWebSessionBridge: NSObject, WKNavigationDelegate {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LibraryWebSessionBridge"
    )
    private static let timeoutDuration: Duration = .seconds(25)

    private let environment: AppEnvironment
    private let sessionVault: SessionVault

    private var cachedCookieHeader: String?
    private var inFlightTask: Task<String?, Error>?

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<String?, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var credentials: ExternalWebCredentials?
    private var hasTriggeredKeycloakSignIn = false
    private var hasSubmittedKeycloakForm = false

    init(
        environment: AppEnvironment = .production,
        sessionVault: SessionVault
    ) {
        self.environment = environment
        self.sessionVault = sessionVault
    }

    func acquireCookieHeader(forceRefresh: Bool) async throws -> String? {
        if !forceRefresh, let cachedCookieHeader, !cachedCookieHeader.isEmpty {
            return cachedCookieHeader
        }
        if forceRefresh {
            cachedCookieHeader = nil
        }
        if let existing = inFlightTask {
            return try await existing.value
        }

        let task = Task<String?, Error> { @MainActor in
            defer { self.inFlightTask = nil }
            let header = try await self.performSilentLibrarySignIn()
            if let header, !header.isEmpty {
                self.cachedCookieHeader = header
            }
            return header
        }
        inFlightTask = task
        return try await task.value
    }

    func clearCachedSession() {
        cachedCookieHeader = nil
        inFlightTask?.cancel()
        inFlightTask = nil
        finish(with: .success(nil))
    }

    private func performSilentLibrarySignIn() async throws -> String? {
        guard let stored = try? sessionVault.loadExternalWebCredentials(),
              !stored.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !stored.password.isEmpty
        else {
            Self.logger.warning("Cannot establish library.vau.edu.vn session: missing stored SSO credentials")
            throw AuthError.sessionExpired("Vui lòng đăng xuất và đăng nhập lại bằng mật khẩu để mở tài liệu Thư viện số")
        }

        credentials = stored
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
            try? await Task.sleep(for: Self.timeoutDuration)
            guard !Task.isCancelled else { return }
            self?.finish(with: .failure(AuthError.networkError("Library SSO timed out")))
        }

        let loginURL = environment.libraryWebBaseURL.appending(path: "auth/login")
        let request = URLRequest(
            url: loginURL,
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
                finish(with: .success(cookieHeader))
                return
            }

            if !hasTriggeredKeycloakSignIn {
                hasTriggeredKeycloakSignIn = true
                await triggerNextAuthKeycloakSignIn(in: webView)
            } else if hasSubmittedKeycloakForm {
                // WKHTTPCookieStore can lag slightly behind a 302 Set-Cookie from NextAuth callback.
                for _ in 0..<4 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard continuation != nil else { return }
                    if let cookieHeader = await extractLibrarySessionCookieHeader(from: webView) {
                        Self.logger.notice("Established production library.vau.edu.vn SSO session")
                        finish(with: .success(cookieHeader))
                        return
                    }
                }
                finish(with: .failure(AuthError.networkError("Không tạo được phiên đăng nhập Thư viện số")))
            }
            return
        }

        if host == ssoHost {
            await inspectOrSubmitKeycloakForm(in: webView)
        }
    }

    private func triggerNextAuthKeycloakSignIn(in webView: WKWebView) async {
        let callbackURL = environment.libraryWebBaseURL.absoluteString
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
                finish(with: .failure(AuthError.networkError("Không khởi tạo được phiên đăng nhập Thư viện số (\(reason))")))
            }
        } catch {
            Self.logger.warning("Library NextAuth CSRF trigger failed: \(error.localizedDescription, privacy: .public)")
            finish(with: .failure(AuthError.networkError(error.localizedDescription)))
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
                finish(with: .failure(AuthError.invalidCredentials))
                return
            }

            if hasForm {
                if hasSubmittedKeycloakForm {
                    finish(with: .failure(AuthError.invalidCredentials))
                    return
                }
                hasSubmittedKeycloakForm = true
                guard let encoded = try? JSONSerialization.data(withJSONObject: [credentials.username, credentials.password]),
                      let jsonArray = String(data: encoded, encoding: .utf8)
                else {
                    finish(with: .failure(AuthError.ssoConfigurationError("Failed to encode credentials")))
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
                finish(with: .failure(AuthError.networkError(error.localizedDescription)))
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
        finish(with: .failure(AuthError.networkError(error.localizedDescription)))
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

    private func finish(with result: Result<String?, Error>) {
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
