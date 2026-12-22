import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUFeatures
import VAUMapEngine
import VAUStorage

@main
struct VAUEduApp: App {
    @State private var sessionStore: AppSessionStore
    @State private var router: AppRouter
    @State private var readingProgressStore: ReadingProgressStore
    @State private var campusMapController: CampusMapController

    init() {
        let sessionVault = SessionVault()
        let cacheStore = LocalCacheStore()
        let preferencesStore = UserPreferencesStore()
        let progressStore = ReadingProgressStore()
        let platformBridge = IOSPlatformBridge(
            environment: .production,
            sessionVault: sessionVault
        )

        self._sessionStore = State(
            initialValue: AppSessionStore(
                environment: .production,
                platformBridge: platformBridge,
                sessionVault: sessionVault,
                preferencesStore: preferencesStore,
                cacheStore: cacheStore,
                demoRepositoryFactory: {
                    IOSDemoStudentRepository()
                }
            )
        )
        self._router = State(initialValue: AppRouter())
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
                guard url.scheme == "vauedu", url.host == "schedule" else { return }
                router.setPath([], for: .schedule)
                router.selectedTab = .schedule
            }
        }
    }
}
