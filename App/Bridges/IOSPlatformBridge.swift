import Foundation
import os
import UIKit
import VAUCore
import VAUStorage

nonisolated struct IOSPlatformBridge: PlatformBridge {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "IOSPlatformBridge"
    )

    let appVersionString: String
    let appBuildNumber: String

    private let environment: AppEnvironment
    private let sessionVault: SessionVault
    private let biometricBridge: BiometricAuthBridge
    private let qrBridge: QRCodeGeneratorBridge
    private let reminderScheduler: StudyReminderScheduler
    private let securityInspector: DeviceSecurityInspector
    private let brightnessController: ScreenBrightnessController
    private let oidcWebViewLogin: KeycloakWebViewLogin
    private let libraryWebSession: LibraryWebSessionBridge

    @MainActor
    init(
        environment: AppEnvironment = .production,
        sessionVault: SessionVault = SessionVault(),
        bundle: Bundle = .main
    ) {
        self.environment = environment
        self.sessionVault = sessionVault
        self.biometricBridge = BiometricAuthBridge()
        self.qrBridge = QRCodeGeneratorBridge()
        self.reminderScheduler = StudyReminderScheduler()
        self.securityInspector = DeviceSecurityInspector()
        self.brightnessController = ScreenBrightnessController()
        self.oidcWebViewLogin = KeycloakWebViewLogin()
        self.libraryWebSession = LibraryWebSessionBridge(
            environment: environment,
            sessionVault: sessionVault
        )

        let shortVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildNumber = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        self.appVersionString = (shortVersion?.isEmpty == false) ? shortVersion! : "1.0.9"
        self.appBuildNumber = (buildNumber?.isEmpty == false) ? buildNumber! : "31"
    }

    func performSilentOIDCLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String
    ) async throws -> SilentOIDCLoginResult {
        try await oidcWebViewLogin.performLogin(
            transaction: transaction,
            username: username,
            password: password,
            environment: environment
        )
    }

    func isBiometricAuthenticationAvailable() async -> Bool {
        biometricBridge.isAvailable()
    }

    func authenticateBiometrically(reason: String) async throws -> Bool {
        try await biometricBridge.authenticate(reason: reason)
    }

    func generateQRCodePNGData(payload: String, pixelSize: Int) async -> Data? {
        qrBridge.generatePNGData(payload: payload, pixelSize: pixelSize)
    }

    func syncStudyReminders(_ reminders: [LocalStudyReminder]) async throws {
        try await reminderScheduler.syncReminders(reminders)
    }

    func listScheduledStudyReminders() async -> [LocalStudyReminder] {
        await reminderScheduler.listScheduledReminders()
    }

    func cancelAllStudyReminders() async {
        await reminderScheduler.cancelAllReminders()
    }

    func openExternalURL(_ url: URL) async -> Bool {
        await openURLOnMain(url)
    }

    @MainActor
    private func openURLOnMain(_ url: URL) async -> Bool {
        await UIApplication.shared.open(url)
    }

    func openAppleMapsDirections(
        destinationName: String,
        address: String,
        latitude: Double,
        longitude: Double
    ) async -> Bool {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        components.queryItems = [
            URLQueryItem(name: "daddr", value: "\(destinationName), \(address)"),
            URLQueryItem(name: "ll", value: String(format: "%.5f,%.5f", latitude, longitude)),
            URLQueryItem(name: "dirflg", value: "w"),
        ]
        guard let url = components.url else { return false }
        return await openExternalURL(url)
    }

    func inspectDeviceSecurity(strictMode: Bool) async -> DeviceSecurityReport {
        await securityInspector.inspect(strictMode: strictMode)
    }

    func loadAdmissionEncryptionKey() async -> String? {
        if let vaultKey = sessionVault.loadAdmissionEncryptionKey()?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !vaultKey.isEmpty
        {
            return vaultKey
        }
        if let plistKey = Bundle.main.object(forInfoDictionaryKey: "VAUAdmissionAESKey") as? String {
            let trimmed = plistKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.hasPrefix("$(") {
                return trimmed
            }
        }
        return nil
    }

    func saveAdmissionEncryptionKey(_ base64Key: String) async throws {
        try sessionVault.saveAdmissionEncryptionKey(base64Key)
    }

    func copyToClipboard(_ text: String) async {
        await MainActor.run {
            UIPasteboard.general.string = text
        }
    }

    func triggerHaptic(_ style: HapticFeedbackStyle) async {
        await MainActor.run {
            switch style {
            case .selection:
                let generator = UISelectionFeedbackGenerator()
                generator.prepare()
                generator.selectionChanged()
            case .lightImpact:
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.prepare()
                generator.impactOccurred()
            case .mediumImpact:
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.prepare()
                generator.impactOccurred()
            case .success:
                let generator = UINotificationFeedbackGenerator()
                generator.prepare()
                generator.notificationOccurred(.success)
            case .warning:
                let generator = UINotificationFeedbackGenerator()
                generator.prepare()
                generator.notificationOccurred(.warning)
            case .error:
                let generator = UINotificationFeedbackGenerator()
                generator.prepare()
                generator.notificationOccurred(.error)
            }
        }
    }

    func setScreenBrightnessBoost(enabled: Bool) async {
        await MainActor.run {
            brightnessController.setBoost(enabled: enabled)
        }
    }

    func acquireLibraryWebCookieHeader(forceRefresh: Bool) async throws -> String? {
        try await libraryWebSession.acquireCookieHeader(forceRefresh: forceRefresh)
    }

    func clearLibraryWebSession() async {
        await libraryWebSession.clearCachedSession()
    }
}
