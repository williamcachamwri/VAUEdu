import Foundation
import SwiftUI
import Testing
import VAUCore
import VAUDesignSystem
import VAUFeatures
import VAUMapEngine
import VAUStorage

private struct StubPlatformBridge: PlatformBridge {
    let appVersionString = "1.0.9"
    let appBuildNumber = "31"

    func performSilentOIDCLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String
    ) async throws -> SilentOIDCLoginResult {
        throw AuthError.cancelled
    }

    func isBiometricAuthenticationAvailable() async -> Bool { false }
    func authenticateBiometrically(reason: String) async throws -> Bool { false }
    func generateQRCodePNGData(payload: String, pixelSize: Int) async -> Data? { nil }
    func syncStudyReminders(_ reminders: [LocalStudyReminder]) async throws {}
    func listScheduledStudyReminders() async -> [LocalStudyReminder] { [] }
    func cancelAllStudyReminders() async {}
    func openExternalURL(_ url: URL) async -> Bool { true }
    func openAppleMapsDirections(
        destinationName: String,
        address: String,
        latitude: Double,
        longitude: Double
    ) async -> Bool { true }
    func inspectDeviceSecurity(strictMode: Bool) async -> DeviceSecurityReport { DeviceSecurityReport() }
    func loadAdmissionEncryptionKey() async -> String? { nil }
    func saveAdmissionEncryptionKey(_ base64Key: String) async throws {}
    func copyToClipboard(_ text: String) async {}
    func triggerHaptic(_ style: HapticFeedbackStyle) async {}
    func setScreenBrightnessBoost(enabled: Bool) async {}
}

@MainActor
@Suite("StudentAppRootView Wiring")
struct StudentAppRootWiringTests {
    @Test func constructsRootViewWithDefaultFallbacksAndCustomSlots() async {
        let suiteName = "vau.tests.root.\(UUID().uuidString)"
        let prefs = UserPreferencesStore(suiteName: suiteName)
        let progress = ReadingProgressStore(suiteName: suiteName)
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let session = AppSessionStore(
            platformBridge: StubPlatformBridge(),
            sessionVault: vault,
            preferencesStore: prefs
        )
        let router = AppRouter()

        await session.bootstrap()
        await session.completeOnboarding()

        let defaultRoot = StudentAppRootView(
            sessionStore: session,
            router: router,
            readingProgressStore: progress
        )
        let customRoot = StudentAppRootView(
            sessionStore: session,
            router: router,
            readingProgressStore: progress,
            scene3DContent: { _, _ in Color.black },
            pdfReaderContent: { _, _, _ in Color.white },
            webPortalContent: { _, _, _ in Color.gray }
        )

        #expect(session.sessionState == .unauthenticated(lastUsername: nil, biometricAvailable: false))
        _ = defaultRoot.body
        _ = customRoot.body
    }

    @Test func routerNavigatesAcrossAllWiredFeatureRoutes() {
        let router = AppRouter()

        router.openRoute(.grades)
        router.openRoute(.semesterGrades(semesterID: "20261"))
        router.openRoute(.gpaWhatIf)
        router.openCampusRoom("F100")
        router.openPortal(.lms(courseID: "010100420101"))

        #expect(router.homePath.count == 5)
        #expect(router.homePath[3] == .campusMap(focusRoom: "F100"))
        #expect(router.homePath[4] == .webPortal(.lms(courseID: "010100420101")))

        router.openRoute(.fullProfile, in: .personal)
        router.openRoute(.admissionsDirectory, in: .personal)
        router.openRoute(.settingsDetail(.bellSchedule), in: .personal)

        #expect(router.selectedTab == .personal)
        #expect(router.personalPath.count == 3)
    }

    @Test func routerRoutesEveryNotificationTargetToExactDestination() {
        let router = AppRouter()
        let classDate = Date(timeIntervalSince1970: 1_800_000_000)

        router.enqueueNotificationTarget(.schedule(date: classDate))
        router.consumePendingNotification()
        #expect(router.selectedTab == .schedule)
        #expect(router.schedulePath.isEmpty)
        #expect(router.requestedScheduleDate == classDate)
        #expect(router.pendingNotificationTarget == nil)

        router.enqueueNotificationTarget(.lms(courseIdentifier: "010151100307", preferTasksTab: false))
        router.consumePendingNotification()
        #expect(router.selectedTab == .home)
        #expect(router.homePath == [.webPortal(.lms(courseID: "010151100307"))])

        router.enqueueNotificationTarget(.examPortal(tab: .register))
        router.consumePendingNotification()
        #expect(router.selectedTab == .personal)
        #expect(router.personalPath == [.webPortal(.examPortal)])
        #expect(router.requestedExamPortalTab == .register)

        router.enqueueNotificationTarget(.examPortal(tab: .schedule))
        router.consumePendingNotification()
        #expect(router.selectedTab == .personal)
        #expect(router.personalPath == [.webPortal(.examPortal)])
        #expect(router.requestedExamPortalTab == .schedule)

        router.enqueueNotificationTarget(.news(articleID: "n-12"))
        router.consumePendingNotification()
        #expect(router.selectedTab == .home)
        #expect(router.homePath == [.newsDetail(articleID: "n-12")])
    }
}
