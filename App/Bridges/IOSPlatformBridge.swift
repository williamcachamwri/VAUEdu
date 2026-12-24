import Foundation
import MapKit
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
    private let portalSSOSession: PortalSSOSessionBridge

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
        self.portalSSOSession = PortalSSOSessionBridge(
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

    func biometricKind() async -> BiometricKind {
        biometricBridge.kind()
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

    func syncLMSDeadlineReminders(_ reminders: [LocalLMSDeadlineReminder]) async throws {
        try await reminderScheduler.syncLMSDeadlineReminders(reminders)
    }

    func postImmediateLMSNotifications(_ alerts: [LocalLMSDeadlineReminder]) async throws {
        try await reminderScheduler.postImmediateLMSNotifications(alerts)
    }

    func listScheduledLMSDeadlineReminders() async -> [LocalLMSDeadlineReminder] {
        await reminderScheduler.listScheduledLMSDeadlineReminders()
    }

    func cancelAllLMSDeadlineReminders() async {
        await reminderScheduler.cancelAllLMSDeadlineReminders()
    }

    func syncExamPortalReminders(_ reminders: [LocalExamPortalReminder]) async throws {
        try await reminderScheduler.syncExamPortalReminders(reminders)
    }

    func postImmediateExamPortalNotifications(_ alerts: [LocalExamPortalReminder]) async throws {
        try await reminderScheduler.postImmediateExamPortalNotifications(alerts)
    }

    func cancelAllExamPortalReminders() async {
        await reminderScheduler.cancelAllExamPortalReminders()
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
        await MainActor.run {
            let location = CLLocation(latitude: latitude, longitude: longitude)
            guard CLLocationCoordinate2DIsValid(location.coordinate) else { return false }
            let item = MKMapItem(location: location, address: MKAddress(fullAddress: address, shortAddress: nil))
            item.name = destinationName
            return item.openInMaps(launchOptions: [
                MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
            ])
        }
    }

    func inspectDeviceSecurity(strictMode: Bool) async -> DeviceSecurityReport {
        await securityInspector.inspect(strictMode: strictMode)
    }

    private static let bundledAdmissionEncryptionKey = "xRjItI2s2KM8To3FvN1t/TieNhbn4ZvtVPoHNGdS4jU="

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
        return Self.bundledAdmissionEncryptionKey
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

    func acquirePortalCookieHeader(for scope: NativePortalScope, forceRefresh: Bool) async throws -> String? {
        try await portalSSOSession.acquireCookieHeader(for: scope, forceRefresh: forceRefresh)
    }

    func clearAllPortalWebSessions() async {
        await portalSSOSession.clearAllSessions()
    }
}
