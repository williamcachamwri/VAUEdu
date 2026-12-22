import Foundation
import os
import UIKit
import VAUCore
import VAUCrypto
import WebKit

@MainActor
final class KeycloakWebViewLogin: NSObject, WKNavigationDelegate {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "KeycloakWebViewLogin"
    )
    private static let timeoutDuration: Duration = .seconds(25)

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<SilentOIDCLoginResult, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var transaction: OIDCAuthorizationTransaction?
    private var environment: AppEnvironment = .production
    private var username: String = ""
    private var password: String = ""
    private var hasSubmittedCredentials = false

    func performLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String,
        environment: AppEnvironment = .production
    ) async throws -> SilentOIDCLoginResult {
        cancelActiveSession(with: AuthError.cancelled)

        self.transaction = transaction
        self.environment = environment
        self.username = username
        self.password = password
        self.hasSubmittedCredentials = false

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            startWebViewFlow(transaction: transaction)
        }
    }

    private func startWebViewFlow(transaction: OIDCAuthorizationTransaction) {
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
            self?.finish(with: .failure(AuthError.networkError("SSO login timed out")))
        }

        let request = URLRequest(
            url: transaction.authorizeURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 20
        )
        view.load(request)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url, let transaction else {
            return .cancel
        }

        let expectedScheme = environment.ssoRedirectScheme.lowercased()
        if url.scheme?.lowercased() == expectedScheme {
            handleRedirectCallback(url: url, transaction: transaction)
            return .cancel
        }

        // Only restrict top-level navigations so Keycloak subresources load normally.
        if navigationAction.targetFrame?.isMainFrame ?? true {
            guard isAllowedKeycloakURL(url) else {
                Self.logger.error("Blocked unexpected SSO navigation host: \(url.host ?? "unknown", privacy: .public)")
                finish(with: .failure(AuthError.ssoConfigurationError("Unexpected SSO redirect host")))
                return .cancel
            }
        }

        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard continuation != nil else { return }

        if let currentURL = webView.url, isRequiredActionURL(currentURL) {
            finish(with: .failure(AuthError.accountActionRequired(currentURL)))
            return
        }

        Task {
            await inspectOrSubmitForm(in: webView)
        }
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        handleNavigationError(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        handleNavigationError(error)
    }

    private func inspectOrSubmitForm(in webView: WKWebView) async {
        guard continuation != nil else { return }

        let probeScript = """
        (() => {
            const feedbackNode = document.querySelector('.kc-feedback-text, #input-error, .alert-error, .pf-v5-c-alert__title');
            const feedback = feedbackNode ? (feedbackNode.innerText || feedbackNode.textContent || '').trim() : '';
            const hasForm = Boolean(document.querySelector('#username') && document.querySelector('#password'));
            const pageText = (document.body ? (document.body.innerText || '') : '').slice(0, 600);
            return JSON.stringify({ hasForm, feedback, pageText });
        })();
        """

        do {
            let raw = try await webView.evaluateJavaScript(probeScript) as? String ?? "{}"
            let payload = parseProbeJSON(raw)

            if !payload.feedback.isEmpty {
                finish(with: .failure(classifyKeycloakFeedback(payload.feedback)))
                return
            }

            if payload.hasForm {
                if hasSubmittedCredentials {
                    finish(with: .failure(AuthError.invalidCredentials))
                    return
                }
                hasSubmittedCredentials = true
                try await submitCredentials(in: webView)
            } else if hasSubmittedCredentials {
                let lowered = payload.pageText.lowercased()
                if lowered.contains("invalid") || lowered.contains("không đúng") || lowered.contains("sai") {
                    finish(with: .failure(AuthError.invalidCredentials))
                } else if lowered.contains("error") && lowered.contains("client") {
                    finish(with: .failure(AuthError.ssoConfigurationError("Keycloak client error")))
                }
            }
        } catch {
            Self.logger.warning("Keycloak form probe failed: \(error.localizedDescription, privacy: .public)")
            if hasSubmittedCredentials {
                finish(with: .failure(AuthError.networkError(error.localizedDescription)))
            }
        }
    }

    private func submitCredentials(in webView: WKWebView) async throws {
        guard
            let encoded = try? JSONSerialization.data(withJSONObject: [username, password]),
            let jsonArray = String(data: encoded, encoding: .utf8)
        else {
            throw AuthError.ssoConfigurationError("Failed to encode credentials")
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
            const form = document.querySelector('#kc-form-login') || userField.form;
            const loginButton = document.querySelector('#kc-login');
            if (loginButton) {
                loginButton.click();
                return true;
            }
            if (form) {
                form.submit();
                return true;
            }
            return false;
        })();
        """

        _ = try await webView.evaluateJavaScript(submitScript)
    }

    private func handleRedirectCallback(
        url: URL,
        transaction: OIDCAuthorizationTransaction
    ) {
        do {
            let result = try PKCEGenerator.parseCallbackURL(
                url,
                expectedState: transaction.state,
                expectedRedirectURI: transaction.redirectURI
            )
            finish(with: .success(result))
        } catch let pkceError as PKCEError {
            finish(with: .failure(mapPKCEError(pkceError)))
        } catch {
            finish(with: .failure(AuthError.networkError(error.localizedDescription)))
        }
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
        Self.logger.error("Keycloak WebView load failed: \(error.localizedDescription, privacy: .public)")
        finish(with: .failure(AuthError.networkError(error.localizedDescription)))
    }

    private func isAllowedKeycloakURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else {
            return false
        }
        guard let actualHost = url.host?.lowercased(),
              let issuerHost = environment.ssoIssuer.host?.lowercased(),
              actualHost == issuerHost
        else {
            return false
        }
        let issuerPath = environment.ssoIssuer.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let expectedPrefix = "/\(issuerPath)/"
        return url.path == "/\(issuerPath)" || url.path.hasPrefix(expectedPrefix)
    }

    private func isRequiredActionURL(_ url: URL) -> Bool {
        let path = url.path.lowercased()
        return path.contains("/login-actions/required-action")
            || path.contains("/login-actions/update-password")
            || path.contains("/login-actions/authenticate") && (url.query?.contains("execution=UPDATE_PASSWORD") ?? false)
    }

    private func classifyKeycloakFeedback(_ feedback: String) -> AuthError {
        let lowered = feedback.lowercased()
        if lowered.contains("temporarily disabled") || lowered.contains("locked") || lowered.contains("tạm khóa") {
            return .accountLocked
        }
        if lowered.contains("disabled") || lowered.contains("vô hiệu") {
            return .accountDisabled
        }
        if lowered.contains("invalid parameter") || lowered.contains("client not found") || lowered.contains("redirect_uri") {
            return .ssoConfigurationError(feedback)
        }
        return .invalidCredentials
    }

    private func mapPKCEError(_ error: PKCEError) -> AuthError {
        switch error {
        case .stateMismatch:
            .invalidState
        case .missingAuthorizationCode:
            .missingAuthorizationCode
        case .invalidCallbackURL, .invalidAuthorizationURL, .randomGenerationFailed:
            .ssoConfigurationError(String(describing: error))
        case let .oauthError(code, description):
            if code == "access_denied" {
                .cancelled
            } else {
                .ssoConfigurationError(description ?? code)
            }
        }
    }

    private func parseProbeJSON(_ raw: String) -> (hasForm: Bool, feedback: String, pageText: String) {
        guard
            let data = raw.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return (false, "", "")
        }
        return (
            hasForm: object["hasForm"] as? Bool ?? false,
            feedback: object["feedback"] as? String ?? "",
            pageText: object["pageText"] as? String ?? ""
        )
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

    private func cancelActiveSession(with error: Error) {
        finish(with: .failure(error))
    }

    private func finish(with result: Result<SilentOIDCLoginResult, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil

        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.removeFromSuperview()
            self.webView = nil
        }

        password = ""
        transaction = nil

        guard let pending = continuation else { return }
        continuation = nil
        pending.resume(with: result)
    }
}
