import os
import SwiftUI
import UserNotifications
import VAUCore
import VAUDesignSystem
import VAUFeatures
import VAUMapEngine
import VAUStorage

private final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = AppNotificationDelegate()

    private struct State {
        var handler: (@MainActor @Sendable (NotificationNavigationTarget) -> Void)?
        var pendingTarget: NotificationNavigationTarget?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func attachHandler(_ handler: @escaping @MainActor @Sendable (NotificationNavigationTarget) -> Void) {
        let queued = state.withLock { current -> NotificationNavigationTarget? in
            current.handler = handler
            let target = current.pendingTarget
            current.pendingTarget = nil
            return target
        }
        if let queued {
            Task { @MainActor in
                handler(queued)
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let target = NotificationNavigationTarget(userInfo: response.notification.request.content.userInfo)
        else { return }

        let activeHandler = state.withLock { current -> (@MainActor @Sendable (NotificationNavigationTarget) -> Void)? in
            if let handler = current.handler {
                return handler
            }
            current.pendingTarget = target
            return nil
        }
        if let activeHandler {
            await MainActor.run {
                activeHandler(target)
            }
        }
    }
}

@main
struct VAUEduApp: App {
    @Environment(\.scenePhase) private var scenePhase

    @State private var sessionStore: AppSessionStore
    @State private var router: AppRouter
    @State private var readingProgressStore: ReadingProgressStore
    @State private var campusMapController: CampusMapController

    init() {
        UNUserNotificationCenter.current().delegate = AppNotificationDelegate.shared

        let sessionVault = SessionVault()
        let cacheStore = LocalCacheStore()
        let preferencesStore = UserPreferencesStore()
        let progressStore = ReadingProgressStore()
        let platformBridge = IOSPlatformBridge(
            environment: .production,
            sessionVault: sessionVault
        )
        let router = AppRouter()

        BackgroundNotificationRefreshManager.shared.register(
            dependencies: .init(
                environment: .production,
                sessionVault: sessionVault,
                preferencesStore: preferencesStore,
                cacheStore: cacheStore,
                platformBridge: platformBridge
            )
        )
        BackgroundNotificationRefreshManager.shared.scheduleNextRefresh()

        AppNotificationDelegate.shared.attachHandler { target in
            router.enqueueNotificationTarget(target)
        }

        self._sessionStore = State(
            initialValue: AppSessionStore(
                environment: .production,
                platformBridge: platformBridge,
                sessionVault: sessionVault,
                preferencesStore: preferencesStore,
                cacheStore: cacheStore
            )
        )
        self._router = State(initialValue: router)
        self._readingProgressStore = State(initialValue: progressStore)
        self._campusMapController = State(initialValue: CampusMapController())
    }

    var body: some Scene {
        WindowGroup {
            StudentAppRootView(
                sessionStore: sessionStore,
                router: router,
                readingProgressStore: readingProgressStore,
                campusMapController: campusMapController,
                scene3DContent: { mapController, palette in
                    SceneKitCampusView(
                        controller: mapController,
                        palette: palette
                    )
                },
                pdfReaderContent: { readerContext, currentPage, theme in
                    PDFKitReaderRepresentable(
                        context: readerContext,
                        currentPage: currentPage,
                        theme: theme
                    )
                },
                webPortalContent: { url, destination, portalState in
                    ExternalAutoLoginWebView(
                        url: url,
                        destination: destination,
                        environment: sessionStore.environment,
                        portalState: portalState,
                        sessionVault: sessionStore.sessionVault,
                        fallbackUsername: sessionStore.currentIdentity?.studentCode
                            ?? sessionStore.rememberedUsername
                    )
                }
            )
            .onOpenURL { url in
                guard url.scheme == "vauedu" else { return }
                switch url.host {
                case "schedule":
                    router.enqueueNotificationTarget(.schedule(date: nil))
                case "lms":
                    router.enqueueNotificationTarget(.lms(courseIdentifier: nil, preferTasksTab: false))
                case "exam":
                    router.enqueueNotificationTarget(.examPortal(tab: .schedule))
                default:
                    break
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    BackgroundNotificationRefreshManager.shared.scheduleNextRefresh()
                }
            }
        }
    }
}
