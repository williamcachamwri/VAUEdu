import CryptoKit
import Foundation
import os
import VAUCore
import VAUNetworking
import VAUStorage

/// Pure-HTTP Keycloak SSO cookie exchange for VAU's native portals (NRL, Support/Voice, DVSV).
/// Uses URLSessionConfiguration.ephemeral's native HTTPCookieStorage so __Host- / SameSite /
/// Expires-comma cookies (NextAuth v5 authjs & ASP.NET Core OIDC Correlation/Nonce) work reliably
/// without WKWebView overhead.
actor PortalSSOSessionBridge {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "PortalSSOSessionBridge"
    )
    private static let cookieKeychainService = "com.vinhkhang.vau.edu.portal-web-cookies-v2"

    private let environment: AppEnvironment
    private let sessionVault: SessionVault
    private let keychainBackend: any KeychainBackend

    private var cachedCookies: [NativePortalScope: (username: String, header: String)] = [:]
    private var inFlight: [NativePortalScope: Task<String?, Error>] = [:]

    init(
        environment: AppEnvironment = .production,
        sessionVault: SessionVault,
        keychainBackend: any KeychainBackend = SecurityKeychainBackend()
    ) {
        self.environment = environment
        self.sessionVault = sessionVault
        self.keychainBackend = keychainBackend
    }

    func acquireCookieHeader(for scope: NativePortalScope, forceRefresh: Bool) async throws -> String? {
        // Voice and Support share the exact same NextAuth Keycloak backend on support.vau.edu.vn.
        let effectiveScope: NativePortalScope = (scope == .voice) ? .support : scope

        guard let stored = try? sessionVault.loadExternalWebCredentials(),
              !stored.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !stored.password.isEmpty
        else {
            throw AuthError.sessionExpired("Vui lòng đăng xuất và đăng nhập lại bằng mật khẩu để kết nối dịch vụ này.")
        }

        let userKey = stored.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let accountKey = "\(effectiveScope.rawValue)::\(userKey)"

        if !forceRefresh {
            if let hit = cachedCookies[effectiveScope],
               hit.username == userKey,
               Self.isReusableCachedHeader(hit.header, for: effectiveScope)
            {
                return hit.header
            }
            if let data = try? keychainBackend.read(service: Self.cookieKeychainService, account: accountKey),
               let persisted = String(data: data, encoding: .utf8),
               Self.isReusableCachedHeader(persisted, for: effectiveScope)
            {
                cachedCookies[effectiveScope] = (userKey, persisted)
                return persisted
            }
        } else {
            cachedCookies.removeValue(forKey: effectiveScope)
            try? keychainBackend.delete(service: Self.cookieKeychainService, account: accountKey)
        }

        if let existing = inFlight[effectiveScope] {
            return try await existing.value
        }

        let env = environment
        let task = Task<String?, Error> {
            try await DirectPortalSSOExecutor.signIn(
                scope: effectiveScope,
                credentials: stored,
                environment: env
            )
        }
        inFlight[effectiveScope] = task
        defer { inFlight.removeValue(forKey: effectiveScope) }

        let header = try await task.value
        if let header, !header.isEmpty {
            cachedCookies[effectiveScope] = (userKey, header)
            if let encoded = header.data(using: .utf8) {
                try? keychainBackend.write(
                    encoded,
                    service: Self.cookieKeychainService,
                    account: accountKey,
                    protection: .standardAfterFirstUnlock
                )
            }
            Self.logger.notice("Established pure-HTTP SSO session for portal scope \(effectiveScope.rawValue, privacy: .public)")
        }
        return header
    }

    private static func isReusableCachedHeader(_ header: String, for scope: NativePortalScope) -> Bool {
        guard !header.isEmpty else { return false }
        if scope == .studentPortal {
            return SVPortalSession.isReusable(header)
        }
        if scope == .portalWeb {
            // portal.vau.edu.vn /bff/v1/integrations/.../tuition-extension requires both
            // `accessToken` and the BFF `auth` cookie minted by POST /bff/auth/callback.
            let names = Set(
                header
                    .split(separator: ";")
                    .compactMap { segment -> String? in
                        let pair = segment.split(separator: "=", maxSplits: 1)
                        guard pair.count == 2 else { return nil }
                        let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !value.isEmpty, value != "deleted" else { return nil }
                        return pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    }
            )
            return names.contains("accessToken") && names.contains("auth")
        }
        return true
    }

    func clearAllSessions() {
        cachedCookies.removeAll()
        for (_, task) in inFlight {
            task.cancel()
        }
        inFlight.removeAll()
        try? keychainBackend.deleteAll(service: Self.cookieKeychainService)
    }
}

private nonisolated enum DirectPortalSSOExecutor {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "DirectPortalSSOExecutor"
    )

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
    private static let browserUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    static func signIn(
        scope: NativePortalScope,
        credentials: ExternalWebCredentials,
        environment: AppEnvironment
    ) async throws -> String {
        let ssoHost = environment.ssoIssuer.host?.lowercased() ?? "sso.vau.edu.vn"
        let targetBaseURL: URL = switch scope {
        case .trainingDays: environment.trainingDaysBaseURL
        case .support, .voice: environment.supportBaseURL
        case .studentServices:
            URL(string: "https://\(environment.studentServicesURL.host ?? "dichvusinhvien.vau.edu.vn")")!
        case .examPortal:
            environment.examPortalBaseURL
        case .portalWeb:
            environment.portalBaseURL
        case .studentPortal:
            environment.studentPortalBaseURL
        case .lms:
            environment.lmsBaseURL
        }
        let targetHost = targetBaseURL.host?.lowercased() ?? ""
        let allowedHosts: Set<String> = [targetHost, ssoHost, "voice.vau.edu.vn", "support.vau.edu.vn"]

        if scope == .studentPortal {
            return try await SVDirectLoginExecutor.signIn(
                credentials: credentials,
                environment: environment
            )
        }
        if scope == .examPortal {
            return try await signInExamPortalPKCE(
                credentials: credentials,
                environment: environment,
                allowedHosts: allowedHosts
            )
        }
        if scope == .portalWeb {
            return try await signInPortalWebPKCE(
                credentials: credentials,
                environment: environment,
                allowedHosts: allowedHosts
            )
        }
        if scope == .lms {
            return try await signInLMS(
                credentials: credentials,
                environment: environment,
                allowedHosts: allowedHosts
            )
        }

        // Use URLSessionConfiguration.ephemeral's built-in ephemeral HTTPCookieStorage (never HTTPCookieStorage()).
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 30
        config.httpAdditionalHeaders = ["User-Agent": browserUA]

        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        guard let cookieStorage = session.configuration.httpCookieStorage else {
            throw AuthError.networkError("Không khởi tạo được kho cookie phiên")
        }

        // Step 1: Obtain the Keycloak authorization URL according to the portal's SSO entry protocol.
        let keycloakAuthURL: URL
        switch scope {
        case .support, .voice:
            keycloakAuthURL = try await startNextAuthKeycloak(
                baseURL: targetBaseURL,
                ssoHost: ssoHost,
                allowedHosts: allowedHosts,
                session: session
            )
        case .trainingDays:
            var comps = URLComponents(url: targetBaseURL.appending(path: "api/auth/sso/login"), resolvingAgainstBaseURL: false)!
            comps.queryItems = [URLQueryItem(name: "redirect", value: "/my/training-days")]
            keycloakAuthURL = try await startRedirectSSO(
                startURL: comps.url!,
                allowedHosts: allowedHosts,
                session: session
            )
        case .studentServices:
            var comps = URLComponents(url: targetBaseURL.appending(path: "api/auth/login"), resolvingAgainstBaseURL: false)!
            comps.queryItems = [URLQueryItem(name: "returnUrl", value: "/vi")]
            keycloakAuthURL = try await startRedirectSSO(
                startURL: comps.url!,
                allowedHosts: allowedHosts,
                session: session
            )
        case .examPortal, .portalWeb, .studentPortal, .lms:
            throw AuthError.networkError("Luồng đăng nhập sử dụng luồng trực tiếp")
        }

        // Step 2: Follow redirects to Keycloak HTML login form.
        var currentURL = keycloakAuthURL
        var loginHTML = ""
        for _ in 0..<6 {
            var req = URLRequest(url: currentURL)
            req.httpMethod = "GET"
            req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let (data, rawResp) = try await session.data(for: req)
            guard let http = rawResp as? HTTPURLResponse else {
                throw AuthError.networkError("Phản hồi SSO không hợp lệ")
            }
            if (300..<400).contains(http.statusCode),
               let next = resolvedRedirectURL(from: http, baseURL: currentURL, allowedHosts: allowedHosts)
            {
                currentURL = next
                continue
            }
            loginHTML = String(data: data, encoding: .utf8) ?? ""
            break
        }

        guard let formAction = extractKeycloakFormAction(from: loginHTML, baseURL: currentURL),
              let actionHost = formAction.host?.lowercased(),
              allowedHosts.contains(actionHost)
        else {
            Self.logger.error("Portal \(scope.rawValue, privacy: .public) login form missing on \(currentURL.host ?? "unknown", privacy: .public)\(currentURL.path, privacy: .public)")
            throw AuthError.networkError("Không tìm thấy biểu mẫu đăng nhập SSO")
        }

        // Step 3: Submit credentials to Keycloak.
        var submitReq = URLRequest(url: formAction)
        submitReq.httpMethod = "POST"
        submitReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        submitReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        submitReq.setValue(currentURL.absoluteString, forHTTPHeaderField: "Referer")
        submitReq.httpBody = formEncoded([
            ("username", credentials.username),
            ("password", credentials.password),
            ("credentialId", ""),
        ])
        let (submitData, submitRaw) = try await session.data(for: submitReq)
        guard let submitResp = submitRaw as? HTTPURLResponse else {
            throw AuthError.networkError("Phản hồi đăng nhập SSO không hợp lệ")
        }

        // Step 4: Handle either HTTP 302 callback redirect OR OpenID Connect `response_mode=form_post` (used by DVSV).
        var nextCallbackURL: URL?
        if (300..<400).contains(submitResp.statusCode) {
            nextCallbackURL = resolvedRedirectURL(from: submitResp, baseURL: formAction, allowedHosts: allowedHosts)
        } else if (200..<300).contains(submitResp.statusCode) {
            let html = String(data: submitData, encoding: .utf8) ?? ""
            if html.contains("input-error") || html.contains("kc-feedback-text") || html.contains("alert-error") {
                throw AuthError.invalidCredentials
            }
            if let (postAction, hiddenFields) = extractAutoPostForm(from: html, baseURL: formAction),
               let postHost = postAction.host?.lowercased(),
               allowedHosts.contains(postHost)
            {
                let (header, redirect) = try await submitAutoPostCallback(
                    actionURL: postAction,
                    fields: hiddenFields,
                    ssoHost: ssoHost,
                    allowedHosts: allowedHosts,
                    targetBaseURL: targetBaseURL,
                    scope: scope,
                    session: session,
                    cookieStorage: cookieStorage
                )
                if let header { return header }
                nextCallbackURL = redirect
            }
        }

        // Step 5: Follow callback hops (including any delayed form_post) on target/SSO hosts to collect final session cookies.
        var hopURL = nextCallbackURL
        for _ in 0..<8 {
            guard let url = hopURL else { break }
            var cbReq = URLRequest(url: url)
            cbReq.httpMethod = "GET"
            cbReq.setValue("application/json,text/html", forHTTPHeaderField: "Accept")
            let (cbData, cbRaw) = try await session.data(for: cbReq)
            guard let cbResp = cbRaw as? HTTPURLResponse else { break }

            if let header = buildTargetCookieHeader(from: cookieStorage, targetBaseURL: targetBaseURL, scope: scope) {
                return header
            }
            if (300..<400).contains(cbResp.statusCode) {
                hopURL = resolvedRedirectURL(from: cbResp, baseURL: url, allowedHosts: allowedHosts)
            } else if (200..<300).contains(cbResp.statusCode),
                      let html = String(data: cbData, encoding: .utf8),
                      let (postAction, hiddenFields) = extractAutoPostForm(from: html, baseURL: url),
                      let postHost = postAction.host?.lowercased(),
                      allowedHosts.contains(postHost)
            {
                let (header, redirect) = try await submitAutoPostCallback(
                    actionURL: postAction,
                    fields: hiddenFields,
                    ssoHost: ssoHost,
                    allowedHosts: allowedHosts,
                    targetBaseURL: targetBaseURL,
                    scope: scope,
                    session: session,
                    cookieStorage: cookieStorage
                )
                if let header { return header }
                hopURL = redirect
            } else {
                break
            }
        }

        if let header = buildTargetCookieHeader(from: cookieStorage, targetBaseURL: targetBaseURL, scope: scope) {
            return header
        }
        let cookieNames = (cookieStorage.cookies ?? []).map(\.name).joined(separator: ",")
        Self.logger.error("Portal \(scope.rawValue, privacy: .public) missing target session cookie; stored=[\(cookieNames, privacy: .public)]")
        throw AuthError.networkError("Không tạo được phiên đăng nhập cho cổng dịch vụ")
    }

    private static func submitAutoPostCallback(
        actionURL: URL,
        fields: [(String, String)],
        ssoHost: String,
        allowedHosts: Set<String>,
        targetBaseURL: URL,
        scope: NativePortalScope,
        session: URLSession,
        cookieStorage: HTTPCookieStorage
    ) async throws -> (header: String?, redirect: URL?) {
        var postReq = URLRequest(url: actionURL)
        postReq.httpMethod = "POST"
        postReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        postReq.setValue("text/html,application/xhtml+xml,*/*", forHTTPHeaderField: "Accept")
        postReq.setValue("https://\(ssoHost)", forHTTPHeaderField: "Origin")
        postReq.setValue("https://\(ssoHost)/", forHTTPHeaderField: "Referer")
        postReq.httpBody = formEncoded(fields)
        let (_, postRaw) = try await session.data(for: postReq)
        guard let postResp = postRaw as? HTTPURLResponse else {
            return (nil, nil)
        }
        Self.logger.notice("Portal \(scope.rawValue, privacy: .public) form_post callback HTTP \(postResp.statusCode, privacy: .public)")
        if scope == .studentServices {
            await primeStudentServicesXSRF(targetBaseURL: targetBaseURL, session: session)
        }
        if let header = buildTargetCookieHeader(from: cookieStorage, targetBaseURL: targetBaseURL, scope: scope) {
            return (header, nil)
        }
        if (300..<400).contains(postResp.statusCode) {
            return (nil, resolvedRedirectURL(from: postResp, baseURL: actionURL, allowedHosts: allowedHosts))
        }
        return (nil, nil)
    }

    private static func startNextAuthKeycloak(
        baseURL: URL,
        ssoHost: String,
        allowedHosts: Set<String>,
        session: URLSession
    ) async throws -> URL {
        let csrfURL = baseURL.appending(path: "api/auth/csrf")
        var csrfReq = URLRequest(url: csrfURL)
        csrfReq.setValue("application/json", forHTTPHeaderField: "Accept")
        let (csrfData, csrfRaw) = try await session.data(for: csrfReq)
        guard let csrfResp = csrfRaw as? HTTPURLResponse,
              (200..<300).contains(csrfResp.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: csrfData) as? [String: Any],
              let csrfToken = obj["csrfToken"] as? String,
              !csrfToken.isEmpty
        else {
            throw AuthError.networkError("Không lấy được mã CSRF từ hệ thống hỗ trợ")
        }

        let origin = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let signinURL = baseURL.appending(path: "api/auth/signin/keycloak")
        let callbackTarget = baseURL.appending(path: "api/auth/session").absoluteString
        var signinReq = URLRequest(url: signinURL)
        signinReq.httpMethod = "POST"
        signinReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        signinReq.setValue(origin, forHTTPHeaderField: "Origin")
        signinReq.setValue("\(origin)/login", forHTTPHeaderField: "Referer")
        signinReq.httpBody = formEncoded([
            ("csrfToken", csrfToken),
            ("callbackUrl", callbackTarget),
        ])
        let (_, signinRaw) = try await session.data(for: signinReq)
        guard let signinResp = signinRaw as? HTTPURLResponse,
              (300..<400).contains(signinResp.statusCode),
              let authLocation = resolvedRedirectURL(from: signinResp, baseURL: signinURL, allowedHosts: allowedHosts)
        else {
            throw AuthError.networkError("Không thể chuyển hướng đăng nhập Keycloak")
        }
        guard authLocation.host?.lowercased() == ssoHost else {
            Self.logger.error("NextAuth redirected unexpectedly to \(authLocation.absoluteString, privacy: .public)")
            throw AuthError.networkError("Hệ thống hỗ trợ từ chối khởi tạo phiên SSO")
        }
        return authLocation
    }

    private static func startRedirectSSO(
        startURL: URL,
        allowedHosts: Set<String>,
        session: URLSession
    ) async throws -> URL {
        var req = URLRequest(url: startURL)
        req.httpMethod = "GET"
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (_, rawResp) = try await session.data(for: req)
        guard let http = rawResp as? HTTPURLResponse,
              (300..<400).contains(http.statusCode),
              let authURL = resolvedRedirectURL(from: http, baseURL: startURL, allowedHosts: allowedHosts)
        else {
            throw AuthError.networkError("Cổng dịch vụ không trả về liên kết SSO")
        }
        return authURL
    }

    private static func buildTargetCookieHeader(
        from storage: HTTPCookieStorage,
        targetBaseURL: URL,
        scope: NativePortalScope
    ) -> String? {
        let probeURL = targetBaseURL.appending(path: "api/")
        let now = Date()
        let matching = (storage.cookies(for: probeURL) ?? []).filter { cookie in
            if let exp = cookie.expiresDate, exp <= now {
                return false
            }
            return !cookie.value.isEmpty
        }
        guard !matching.isEmpty else { return nil }

        let hasSessionCookie = matching.contains { cookie in
            let lower = cookie.name.lowercased()
            switch scope {
            case .support, .voice:
                return lower.contains("session-token")
            case .trainingDays:
                return !lower.contains("sso_state") && !lower.contains("csrf")
            case .studentServices:
                return lower == "vaa_psp_session"
                    || (lower.contains("session")
                        && !lower.contains("correlation")
                        && !lower.contains("nonce")
                        && !lower.contains("antiforgery")
                        && !lower.contains("xsrf")
                        && !lower.contains("csrf"))
            case .examPortal, .portalWeb, .studentPortal, .lms:
                return false
            }
        }
        guard hasSessionCookie else { return nil }

        let header = matching
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        return header.isEmpty ? nil : header
    }

    private static func primeStudentServicesXSRF(
        targetBaseURL: URL,
        session: URLSession
    ) async {
        var meReq = URLRequest(url: targetBaseURL.appending(path: "api/auth/me"))
        meReq.httpMethod = "GET"
        meReq.setValue("application/json", forHTTPHeaderField: "Accept")
        _ = try? await session.data(for: meReq)
    }

    /// Pure-HTTP Keycloak OIDC + PKCE (S256) exchange via thi.vau.edu.vn/bff/auth/sso/callback.
    /// Returns a Bearer access token string for https://thi-api.vau.edu.vn/api/v1.
    private static func signInExamPortalPKCE(
        credentials: ExternalWebCredentials,
        environment: AppEnvironment,
        allowedHosts: Set<String>
    ) async throws -> String {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 30
        config.httpAdditionalHeaders = ["User-Agent": browserUA]

        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let state = base64URLEncode(randomBytes(24))
        let codeVerifier = base64URLEncode(randomBytes(48))
        let codeChallenge = base64URLEncode(Data(SHA256.hash(data: Data(codeVerifier.utf8))))
        let redirectURI = environment.examPortalBaseURL.appending(path: "auth/callback").absoluteString

        guard var comps = URLComponents(url: environment.oidcAuthorizationURL, resolvingAgainstBaseURL: false) else {
            throw AuthError.networkError("Không tạo được liên kết SSO Cổng thi")
        }
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: "vaa-exam-web"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid profile email"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        guard let authURL = comps.url else {
            throw AuthError.networkError("Liên kết SSO Cổng thi không hợp lệ")
        }

        // 1. Fetch Keycloak login HTML form
        var formReq = URLRequest(url: authURL)
        formReq.httpMethod = "GET"
        formReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (formData, _) = try await session.data(for: formReq)
        let html = String(data: formData, encoding: .utf8) ?? ""
        guard let formAction = extractKeycloakFormAction(from: html, baseURL: authURL),
              let actionHost = formAction.host?.lowercased(),
              allowedHosts.contains(actionHost)
        else {
            throw AuthError.networkError("Không tìm thấy biểu mẫu đăng nhập SSO Cổng thi")
        }

        // 2. Submit student credentials to Keycloak
        var submitReq = URLRequest(url: formAction)
        submitReq.httpMethod = "POST"
        submitReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        submitReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        submitReq.setValue(authURL.absoluteString, forHTTPHeaderField: "Referer")
        submitReq.httpBody = formEncoded([
            ("username", credentials.username),
            ("password", credentials.password),
            ("credentialId", ""),
        ])
        let (submitData, submitRaw) = try await session.data(for: submitReq)
        guard let submitResp = submitRaw as? HTTPURLResponse else {
            throw AuthError.networkError("Phản hồi đăng nhập Cổng thi không hợp lệ")
        }
        if (200..<300).contains(submitResp.statusCode) {
            let bodyText = String(data: submitData, encoding: .utf8) ?? ""
            if bodyText.contains("input-error") || bodyText.contains("kc-feedback-text") || bodyText.contains("alert-error") {
                throw AuthError.invalidCredentials
            }
        }
        guard (300..<400).contains(submitResp.statusCode),
              let callbackURL = resolvedRedirectURL(from: submitResp, baseURL: formAction, allowedHosts: allowedHosts),
              let cbComps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let code = cbComps.queryItems?.first(where: { $0.name == "code" })?.value,
              let returnedState = cbComps.queryItems?.first(where: { $0.name == "state" })?.value,
              returnedState == state,
              !code.isEmpty
        else {
            throw AuthError.networkError("Không nhận được mã xác thực PKCE từ SSO")
        }

        // 3. Exchange PKCE code via thi.vau.edu.vn/bff/auth/sso/callback
        let bffURL = environment.examPortalBaseURL.appending(path: "bff/auth/sso/callback")
        var bffReq = URLRequest(url: bffURL)
        bffReq.httpMethod = "POST"
        bffReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        bffReq.setValue("application/json", forHTTPHeaderField: "Accept")
        bffReq.setValue(environment.examPortalBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
        bffReq.httpBody = try JSONSerialization.data(withJSONObject: [
            "code": code,
            "state": returnedState,
            "codeVerifier": codeVerifier,
        ])
        let (bffData, bffRaw) = try await session.data(for: bffReq)
        guard let bffResp = bffRaw as? HTTPURLResponse,
              (200..<300).contains(bffResp.statusCode),
              let json = try? JSONSerialization.jsonObject(with: bffData) as? [String: Any],
              let token = json["accessToken"] as? String,
              !token.isEmpty
        else {
            throw AuthError.networkError("Không thể đổi mã SSO sang phiên Cổng thi")
        }
        return "Bearer \(token)"
    }

    /// Direct PKCE OIDC flow for `portal.vau.edu.vn` (`client_id=vaa-portal-web`) exchanged
    /// through `POST /bff/auth/callback` so the full portal BFF cookie jar (`accessToken`, `auth`,
    /// `portalUserType`, etc.) is established for SAMS Conduct (`/bff/sams/v1/...`), Tuition
    /// Billing (`/bff/v1/student/...`), and Tuition Extension (`/bff/v1/integrations/...`).
    private static func signInPortalWebPKCE(
        credentials: ExternalWebCredentials,
        environment: AppEnvironment,
        allowedHosts: Set<String>
    ) async throws -> String {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 30
        config.httpAdditionalHeaders = ["User-Agent": browserUA]

        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        guard let cookieStorage = session.configuration.httpCookieStorage else {
            throw AuthError.networkError("Không khởi tạo được kho cookie phiên cổng sinh viên")
        }

        let codeVerifier = base64URLEncode(randomBytes(32))
        let codeChallenge = base64URLEncode(Data(SHA256.hash(data: Data(codeVerifier.utf8))))
        let state = base64URLEncode(randomBytes(16))
        let redirectURI = environment.portalBaseURL
            .appending(path: "auth/callback")
            .absoluteString

        var authComps = URLComponents(
            url: environment.ssoIssuer.appending(path: "protocol/openid-connect/auth"),
            resolvingAgainstBaseURL: false
        )!
        authComps.queryItems = [
            URLQueryItem(name: "client_id", value: "vaa-portal-web"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid profile email roles"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        guard let authURL = authComps.url else {
            throw AuthError.ssoConfigurationError("Liên kết SSO Cổng sinh viên VAU không hợp lệ")
        }

        var loginReq = URLRequest(url: authURL)
        loginReq.httpMethod = "GET"
        loginReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (loginData, loginRaw) = try await session.data(for: loginReq)
        guard let loginResp = loginRaw as? HTTPURLResponse,
              (200..<300).contains(loginResp.statusCode),
              let loginHTML = String(data: loginData, encoding: .utf8),
              let formAction = extractKeycloakFormAction(from: loginHTML, baseURL: authURL),
              let actionHost = formAction.host?.lowercased(),
              allowedHosts.contains(actionHost)
        else {
            throw AuthError.networkError("Không tìm thấy biểu mẫu đăng nhập SSO Cổng sinh viên VAU")
        }

        var submitReq = URLRequest(url: formAction)
        submitReq.httpMethod = "POST"
        submitReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        submitReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        submitReq.setValue(authURL.absoluteString, forHTTPHeaderField: "Referer")
        submitReq.httpBody = formEncoded([
            ("username", credentials.username),
            ("password", credentials.password),
            ("credentialId", ""),
        ])
        let (submitData, submitRaw) = try await session.data(for: submitReq)
        guard let submitResp = submitRaw as? HTTPURLResponse else {
            throw AuthError.networkError("Phản hồi đăng nhập SSO không hợp lệ")
        }
        if (200..<300).contains(submitResp.statusCode) {
            let bodyText = String(data: submitData, encoding: .utf8) ?? ""
            if bodyText.contains("input-error") || bodyText.contains("kc-feedback-text") || bodyText.contains("alert-error") {
                throw AuthError.invalidCredentials
            }
        }
        guard (300..<400).contains(submitResp.statusCode),
              let callbackURL = resolvedRedirectURL(from: submitResp, baseURL: formAction, allowedHosts: allowedHosts),
              let cbComps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let code = cbComps.queryItems?.first(where: { $0.name == "code" })?.value,
              let returnedState = cbComps.queryItems?.first(where: { $0.name == "state" })?.value,
              returnedState == state,
              !code.isEmpty
        else {
            throw AuthError.networkError("Không nhận được mã xác thực PKCE từ SSO")
        }

        let sessionState = cbComps.queryItems?.first(where: { $0.name == "session_state" })?.value
        let portalOrigin = environment.portalBaseURL.absoluteString
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let callbackEndpoint = environment.portalBaseURL.appending(path: "bff/auth/callback")
        var payload: [String: Any] = [
            "code": code,
            "state": returnedState,
            "expectedState": state,
            "codeVerifier": codeVerifier,
            "redirectUri": redirectURI,
        ]
        if let sessionState, !sessionState.isEmpty {
            payload["sessionState"] = sessionState
        }

        var bffReq = URLRequest(url: callbackEndpoint)
        bffReq.httpMethod = "POST"
        bffReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        bffReq.setValue("application/json", forHTTPHeaderField: "Accept")
        bffReq.setValue(portalOrigin, forHTTPHeaderField: "Origin")
        bffReq.setValue(redirectURI, forHTTPHeaderField: "Referer")
        bffReq.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, bffRaw) = try await session.data(for: bffReq)
        guard let bffResp = bffRaw as? HTTPURLResponse,
              (200..<300).contains(bffResp.statusCode)
        else {
            throw AuthError.networkError("Không thể đổi mã SSO sang phiên Cổng sinh viên VAU")
        }

        var mergedCookies: [String: String] = [:]
        for cookie in cookieStorage.cookies(for: environment.portalBaseURL.appending(path: "bff/v1/")) ?? [] {
            let value = cookie.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty && value != "deleted" {
                mergedCookies[cookie.name] = value
            }
        }
        if let headerFields = bffResp.allHeaderFields as? [String: String] {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: callbackEndpoint) {
                let value = cookie.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty && value != "deleted" {
                    mergedCookies[cookie.name] = value
                }
            }
        }

        guard let accessToken = mergedCookies["accessToken"], !accessToken.isEmpty,
              let authCookie = mergedCookies["auth"], !authCookie.isEmpty
        else {
            throw AuthError.networkError("Phiên Cổng sinh viên VAU thiếu cookie xác thực")
        }

        return mergedCookies
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }

    /// Pure-HTTP Keycloak OAuth2 SSO for Moodle (`lms.vau.edu.vn`) followed by
    /// `admin/tool/mobile/launch.php` to mint an official Moodle Mobile Web Service token
    /// alongside the authenticated `MoodleSession` cookie.
    private static func signInLMS(
        credentials: ExternalWebCredentials,
        environment: AppEnvironment,
        allowedHosts: Set<String>
    ) async throws -> String {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.timeoutIntervalForRequest = 16
        config.timeoutIntervalForResource = 35
        config.httpAdditionalHeaders = ["User-Agent": browserUA]

        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        guard let cookieStorage = session.configuration.httpCookieStorage else {
            throw AuthError.networkError("Không khởi tạo được kho cookie phiên LMS")
        }

        // 1. Touch /login/index.php to obtain MoodleSession and initial sesskey.
        let loginEntryURL = environment.lmsLoginURL
        var entryReq = URLRequest(url: loginEntryURL)
        entryReq.httpMethod = "GET"
        entryReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (entryData, entryRaw) = try await session.data(for: entryReq)
        guard let entryResp = entryRaw as? HTTPURLResponse else {
            throw AuthError.networkError("Không kết nối được VAU LMS")
        }

        var initialSesskey: String?
        if let location = entryResp.value(forHTTPHeaderField: "Location"),
           let locURL = URL(string: location, relativeTo: loginEntryURL)?.absoluteURL,
           let comps = URLComponents(url: locURL, resolvingAgainstBaseURL: false)
        {
            initialSesskey = comps.queryItems?.first(where: { $0.name == "sesskey" })?.value
        }
        if initialSesskey == nil, let entryHTML = String(data: entryData, encoding: .utf8) {
            initialSesskey = entryHTML.firstMatch(of: #/"sesskey"\s*:\s*"([^"]+)"/#).map { String($0.output.1) }
        }
        guard let sesskey = initialSesskey, !sesskey.isEmpty else {
            throw AuthError.networkError("Không lấy được mã phiên SSO của LMS")
        }

        // 2. Start Moodle OAuth2 (VAU ID, id=2) redirect to Keycloak (`client_id=vau-lms`).
        var oauthComps = URLComponents(
            url: environment.lmsBaseURL.appending(path: "auth/oauth2/login.php"),
            resolvingAgainstBaseURL: false
        )!
        oauthComps.queryItems = [
            URLQueryItem(name: "id", value: "2"),
            URLQueryItem(name: "wantsurl", value: "/my/"),
            URLQueryItem(name: "sesskey", value: sesskey),
        ]
        guard var currentURL = oauthComps.url else {
            throw AuthError.ssoConfigurationError("Liên kết SSO LMS không hợp lệ")
        }

        var loginHTML = ""
        for _ in 0..<6 {
            var req = URLRequest(url: currentURL)
            req.httpMethod = "GET"
            req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let (data, rawResp) = try await session.data(for: req)
            guard let http = rawResp as? HTTPURLResponse else {
                throw AuthError.networkError("Phản hồi SSO LMS không hợp lệ")
            }
            if (300..<400).contains(http.statusCode),
               let next = resolvedRedirectURL(from: http, baseURL: currentURL, allowedHosts: allowedHosts)
            {
                currentURL = next
                continue
            }
            loginHTML = String(data: data, encoding: .utf8) ?? ""
            break
        }

        guard let formAction = extractKeycloakFormAction(from: loginHTML, baseURL: currentURL),
              let actionHost = formAction.host?.lowercased(),
              allowedHosts.contains(actionHost)
        else {
            throw AuthError.networkError("Không tìm thấy biểu mẫu đăng nhập SSO LMS")
        }

        // 3. Submit credentials to Keycloak.
        var submitReq = URLRequest(url: formAction)
        submitReq.httpMethod = "POST"
        submitReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        submitReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        submitReq.setValue(currentURL.absoluteString, forHTTPHeaderField: "Referer")
        submitReq.httpBody = formEncoded([
            ("username", credentials.username),
            ("password", credentials.password),
            ("credentialId", ""),
        ])
        let (submitData, submitRaw) = try await session.data(for: submitReq)
        guard let submitResp = submitRaw as? HTTPURLResponse else {
            throw AuthError.networkError("Phản hồi đăng nhập LMS không hợp lệ")
        }
        if (200..<300).contains(submitResp.statusCode) {
            let bodyText = String(data: submitData, encoding: .utf8) ?? ""
            if bodyText.contains("input-error") || bodyText.contains("kc-feedback-text") || bodyText.contains("alert-error") {
                throw AuthError.invalidCredentials
            }
        }
        guard (300..<400).contains(submitResp.statusCode),
              var hopURL = resolvedRedirectURL(from: submitResp, baseURL: formAction, allowedHosts: allowedHosts)
        else {
            throw AuthError.networkError("Keycloak không chuyển hướng về LMS sau khi đăng nhập")
        }

        // 4. Follow callback hops through /admin/oauth2callback.php -> /my/courses.php.
        var authedSesskey: String?
        var authedUserID: Int?
        for _ in 0..<10 {
            var hopReq = URLRequest(url: hopURL)
            hopReq.httpMethod = "GET"
            hopReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let (hopData, hopRaw) = try await session.data(for: hopReq)
            guard let hopResp = hopRaw as? HTTPURLResponse else { break }
            if (300..<400).contains(hopResp.statusCode),
               let next = resolvedRedirectURL(from: hopResp, baseURL: hopURL, allowedHosts: allowedHosts)
            {
                hopURL = next
                continue
            }
            if let finalHTML = String(data: hopData, encoding: .utf8) {
                authedSesskey = finalHTML.firstMatch(of: #/"sesskey"\s*:\s*"([^"]+)"/#).map { String($0.output.1) }
                if let uidMatch = finalHTML.firstMatch(of: #/data-userid=["'](\d+)["']/#) {
                    authedUserID = Int(uidMatch.output.1)
                } else if let uidMatch = finalHTML.firstMatch(of: #/"userId"\s*:\s*(\d+)/#) {
                    authedUserID = Int(uidMatch.output.1)
                }
            }
            break
        }

        // 5. Mint official Moodle Mobile Web Service token via admin/tool/mobile/launch.php.
        let passport = base64URLEncode(randomBytes(12))
        var launchComps = URLComponents(
            url: environment.lmsBaseURL.appending(path: "admin/tool/mobile/launch.php"),
            resolvingAgainstBaseURL: false
        )!
        launchComps.queryItems = [
            URLQueryItem(name: "service", value: "moodle_mobile_app"),
            URLQueryItem(name: "passport", value: passport),
        ]
        guard let launchURL = launchComps.url else {
            throw AuthError.ssoConfigurationError("Không tạo được liên kết cấp token LMS")
        }

        var launchReq = URLRequest(url: launchURL)
        launchReq.httpMethod = "GET"
        launchReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (launchData, launchRaw) = try await session.data(for: launchReq)
        guard let launchResp = launchRaw as? HTTPURLResponse else {
            throw AuthError.networkError("Không nhận được phản hồi cấp token LMS")
        }

        var schemeTokenString = launchResp.value(forHTTPHeaderField: "Location")
        if schemeTokenString == nil || !(schemeTokenString?.contains("moodlemobile://token=") ?? false),
           let launchHTML = String(data: launchData, encoding: .utf8),
           let match = launchHTML.firstMatch(of: #/moodlemobile:\/\/token=([A-Za-z0-9+\/_=-]+)/#)
        {
            schemeTokenString = String(match.0)
        }

        guard let tokenLink = schemeTokenString,
              let range = tokenLink.range(of: "moodlemobile://token=")
        else {
            throw AuthError.networkError("Không lấy được mã truy cập Moodle Mobile từ VAU LMS")
        }
        let encodedPayload = String(tokenLink[range.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decodedData = Data(base64Encoded: encodedPayload),
              let decodedText = String(data: decodedData, encoding: .utf8)
        else {
            throw AuthError.networkError("Mã truy cập LMS không đúng định dạng")
        }
        let tokenParts = decodedText.components(separatedBy: ":::")
        guard tokenParts.count >= 2, !tokenParts[1].isEmpty else {
            throw AuthError.networkError("Không đọc được wstoken từ VAU LMS")
        }
        let wsToken = tokenParts[1]

        let lmsCookies = (cookieStorage.cookies(for: environment.lmsBaseURL.appending(path: "my/")) ?? [])
            .filter { !$0.value.isEmpty && $0.value != "deleted" && $0.name != "tool_mobile_launch" }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")

        let payload = LMSSessionCredentials(
            wsToken: wsToken,
            cookieHeader: lmsCookies.isEmpty ? nil : lmsCookies,
            sesskey: authedSesskey,
            userID: authedUserID
        )
        return payload.encodedHeaderPayload()
    }

    private static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        for idx in 0..<count {
            bytes[idx] = UInt8.random(in: 0...255)
        }
        return Data(bytes)
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func resolvedRedirectURL(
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

    private static func extractKeycloakFormAction(from html: String, baseURL: URL) -> URL? {
        let formPattern = #/<form[^>]*id=["']kc-form-login["'][^>]*>/#.ignoresCase()
        guard let match = html.firstMatch(of: formPattern) else { return nil }
        let tag = String(match.0)
        let actionPattern = #/action=["']([^"']+)["']/#.ignoresCase()
        guard let actionMatch = tag.firstMatch(of: actionPattern) else { return nil }
        let raw = decodeHTMLAttr(String(actionMatch.output.1))
        return URL(string: raw, relativeTo: baseURL)?.absoluteURL
    }

    private static func extractAutoPostForm(from html: String, baseURL: URL) -> (URL, [(String, String)])? {
        let formPattern = #/<form([^>]*)>([\s\S]*?)</form>/#.ignoresCase()
        let actionPattern = #/action=["']([^"']+)["']/#.ignoresCase()
        let inputPattern = #/<input[^>]*>/#.ignoresCase()
        let namePattern = #/name=["']([^"']+)["']/#.ignoresCase()
        let valuePattern = #/value=["']([^"']*)["']/#.ignoresCase()

        for formMatch in html.matches(of: formPattern) {
            let attrs = String(formMatch.output.1)
            let body = String(formMatch.output.2)
            guard let actionMatch = attrs.firstMatch(of: actionPattern) else { continue }
            let rawAction = decodeHTMLAttr(String(actionMatch.output.1))
            guard let actionURL = URL(string: rawAction, relativeTo: baseURL)?.absoluteURL else { continue }

            var fields: [(String, String)] = []
            for inputMatch in body.matches(of: inputPattern) {
                let tag = String(inputMatch.0)
                guard let nameMatch = tag.firstMatch(of: namePattern) else { continue }
                let val = tag.firstMatch(of: valuePattern).map { decodeHTMLAttr(String($0.output.1)) } ?? ""
                fields.append((decodeHTMLAttr(String(nameMatch.output.1)), val))
            }
            if fields.contains(where: { $0.0 == "code" || $0.0 == "state" || $0.0 == "id_token" }) {
                return (actionURL, fields)
            }
        }
        return nil
    }

    private static func decodeHTMLAttr(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x2F;", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func formEncoded(_ pairs: [(String, String)]) -> Data {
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
