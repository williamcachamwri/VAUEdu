import Foundation
import os
import SwiftUI
import UIKit
import VAUCore
import VAUFeatures
import VAUStorage
import WebKit

struct ExternalAutoLoginWebView: UIViewRepresentable {
    let url: URL
    let destination: WebPortalDestination
    let environment: AppEnvironment
    let portalState: ExternalPortalState
    let sessionVault: SessionVault
    let fallbackUsername: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(
            destination: destination,
            environment: environment,
            portalState: portalState,
            sessionVault: sessionVault,
            fallbackUsername: fallbackUsername
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.allowsInlineMediaPlayback = true

        let controller = WKUserContentController()
        let fileBridge = VaaFileBridgeHandler(portalState: portalState)
        context.coordinator.fileBridge = fileBridge
        controller.addUserScript(VaaFileBridgeHandler.bootstrapUserScript())
        controller.add(WeakScriptMessageProxy(target: fileBridge), name: VaaFileBridgeHandler.handlerName)
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear

        context.coordinator.attach(webView: webView, initialURL: url)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.syncFromState(webView: webView, targetURL: url)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: VaaFileBridgeHandler.handlerName
        )
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        private static let logger = Logger(
            subsystem: "com.vinhkhang.vau.edu",
            category: "ExternalAutoLoginWebView"
        )

        private let destination: WebPortalDestination
        private let environment: AppEnvironment
        private let portalState: ExternalPortalState
        private let sessionVault: SessionVault
        private let fallbackUsername: String?

        var fileBridge: VaaFileBridgeHandler?

        private weak var webView: WKWebView?
        private var observations: [NSKeyValueObservation] = []
        private var lastReloadCounter: Int = 0
        private var lastReauthCounter: Int = 0
        private var lastSubmittedPassword: String?
        private var loadedInitialURL: URL?
        private var autoLoginAttempts: Int = 0
        private var activeDownloadDestinations: [ObjectIdentifier: (fileName: String, url: URL)] = [:]

        init(
            destination: WebPortalDestination,
            environment: AppEnvironment,
            portalState: ExternalPortalState,
            sessionVault: SessionVault,
            fallbackUsername: String?
        ) {
            self.destination = destination
            self.environment = environment
            self.portalState = portalState
            self.sessionVault = sessionVault
            self.fallbackUsername = fallbackUsername
            self.lastReloadCounter = portalState.reloadCounter
            self.lastReauthCounter = portalState.reauthenticateCounter
        }

        func attach(webView: WKWebView, initialURL: URL) {
            self.webView = webView
            self.loadedInitialURL = initialURL

            observations = [
                webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
                    let isLoading = change.newValue ?? false
                    Task { @MainActor in
                        self?.portalState.isLoading = isLoading
                    }
                },
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                    let progress = change.newValue ?? 0.0
                    Task { @MainActor in
                        self?.portalState.estimatedProgress = progress
                    }
                },
                webView.observe(\.title, options: [.new]) { [weak self] _, change in
                    let rawTitle = (change.newValue ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
                    Task { @MainActor in
                        self?.portalState.pageTitle = title
                    }
                },
                webView.observe(\.url, options: [.new]) { [weak self] _, change in
                    let nextURL = change.newValue ?? nil
                    Task { @MainActor in
                        self?.portalState.currentURL = nextURL
                    }
                },
            ]
        }

        func syncFromState(webView: WKWebView, targetURL: URL) {
            if loadedInitialURL != targetURL {
                loadedInitialURL = targetURL
                autoLoginAttempts = 0
                webView.load(URLRequest(url: targetURL))
            }

            if portalState.reloadCounter != lastReloadCounter {
                lastReloadCounter = portalState.reloadCounter
                webView.reload()
            }

            if portalState.reauthenticateCounter != lastReauthCounter {
                lastReauthCounter = portalState.reauthenticateCounter
                autoLoginAttempts = 0
                if let submitted = portalState.lastSubmittedSSOPassword, !submitted.isEmpty {
                    lastSubmittedPassword = submitted
                }
                Task {
                    await attemptKeycloakAutoLogin(in: webView, allowPromptIfMissing: true)
                }
            }
        }

        func detach() {
            observations.forEach { $0.invalidate() }
            observations.removeAll()
            fileBridge?.cleanupActiveTransfers()
            webView?.navigationDelegate = nil
            webView?.uiDelegate = nil
            webView = nil
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let targetURL = navigationAction.request.url else {
                return .cancel
            }

            let scheme = targetURL.scheme?.lowercased() ?? ""
            if scheme == "tel" || scheme == "mailto" {
                _ = await UIApplication.shared.open(targetURL)
                return .cancel
            }

            if scheme == "about" || scheme == "blob" || scheme == "data" {
                return .allow
            }

            guard scheme == "https" || scheme == "http" else {
                Self.logger.notice("Blocked unsupported portal URL scheme: \(scheme, privacy: .public)")
                portalState.markSecurityBlocked("Blocked unsupported URL scheme: \(scheme)")
                return .cancel
            }

            if navigationAction.shouldPerformDownload {
                return .download
            }
            return .allow
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse
        ) async -> WKNavigationResponsePolicy {
            if !navigationResponse.canShowMIMEType {
                return .download
            }
            return .allow
        }

        func webView(
            _ webView: WKWebView,
            navigationAction: WKNavigationAction,
            didBecome download: WKDownload
        ) {
            download.delegate = self
        }

        func webView(
            _ webView: WKWebView,
            navigationResponse: WKNavigationResponse,
            didBecome download: WKDownload
        ) {
            download.delegate = self
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            portalState.isLoading = false
            portalState.currentURL = webView.url

            guard destination.requiresKeycloakAutoLogin,
                  let currentURL = webView.url,
                  isKeycloakHost(currentURL)
            else {
                return
            }

            Task {
                await attemptKeycloakAutoLogin(in: webView, allowPromptIfMissing: true)
            }
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            handleLoadError(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            handleLoadError(error)
        }

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String
        ) async -> URL? {
            let safeName = URL(fileURLWithPath: suggestedFilename).lastPathComponent
            let fileName = safeName.isEmpty ? "vau-download.bin" : safeName
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("VAUWebDownloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destinationURL = folder.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(fileName)")
            activeDownloadDestinations[ObjectIdentifier(download)] = (fileName, destinationURL)
            portalState.downloadState = .downloading(fileName: fileName, progress: nil)
            return destinationURL
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let item = activeDownloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else {
                return
            }
            portalState.downloadState = .completed(fileName: item.fileName)
            fileBridge?.presentShareSheet(for: item.url)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            activeDownloadDestinations.removeValue(forKey: ObjectIdentifier(download))
            Self.logger.warning("WebView download failed: \(error.localizedDescription, privacy: .public)")
            portalState.downloadState = .failed(message: error.localizedDescription)
        }

        private func attemptKeycloakAutoLogin(
            in webView: WKWebView,
            allowPromptIfMissing: Bool
        ) async {
            let probeScript = """
            (() => {
                const feedbackNode = document.querySelector('.kc-feedback-text, #input-error, .alert-error');
                const feedback = feedbackNode ? (feedbackNode.innerText || feedbackNode.textContent || '').trim() : '';
                const hasForm = Boolean(document.querySelector('#username') && document.querySelector('#password'));
                return JSON.stringify({ hasForm, feedback });
            })();
            """

            guard
                let raw = (try? await webView.evaluateJavaScript(probeScript)) as? String,
                let data = raw.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                return
            }

            let hasForm = object["hasForm"] as? Bool ?? false
            let feedback = object["feedback"] as? String ?? ""
            guard hasForm else { return }

            if !feedback.isEmpty || autoLoginAttempts >= 1 {
                portalState.presentSSOPasswordPrompt(
                    error: feedback.isEmpty ? nil : feedback
                )
                return
            }

            guard let credentials = resolveSSOCredentials() else {
                if allowPromptIfMissing {
                    portalState.presentSSOPasswordPrompt(error: nil)
                }
                return
            }

            guard
                let encoded = try? JSONSerialization.data(
                    withJSONObject: [credentials.username, credentials.password]
                ),
                let jsonArray = String(data: encoded, encoding: .utf8)
            else {
                return
            }

            autoLoginAttempts += 1
            let submitScript = """
            (() => {
                const creds = \(jsonArray);
                const userField = document.querySelector('#username');
                const passField = document.querySelector('#password');
                if (!userField || !passField) { return false; }
                userField.value = creds[0];
                userField.dispatchEvent(new Event('input', { bubbles: true }));
                passField.value = creds[1];
                passField.dispatchEvent(new Event('input', { bubbles: true }));
                const loginButton = document.querySelector('#kc-login');
                if (loginButton) { loginButton.click(); return true; }
                const form = document.querySelector('#kc-form-login') || userField.form;
                if (form) { form.submit(); return true; }
                return false;
            })();
            """

            do {
                _ = try await webView.evaluateJavaScript(submitScript)
            } catch {
                Self.logger.warning("Keycloak auto-login JS evaluation failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        private func resolveSSOCredentials() -> ExternalWebCredentials? {
            if let password = lastSubmittedPassword ?? portalState.lastSubmittedSSOPassword,
               !password.isEmpty,
               let username = (try? sessionVault.loadExternalWebCredentials())?.username ?? fallbackUsername,
               !username.isEmpty
            {
                return ExternalWebCredentials(username: username, password: password)
            }
            return try? sessionVault.loadExternalWebCredentials()
        }

        private func isKeycloakHost(_ url: URL) -> Bool {
            guard let host = url.host?.lowercased(),
                  let ssoHost = environment.ssoIssuer.host?.lowercased()
            else {
                return false
            }
            return host == ssoHost
        }

        private func handleLoadError(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
                return
            }
            portalState.isLoading = false
            Self.logger.warning("Portal WebView error: \(error.localizedDescription, privacy: .public)")
        }
    }
}
