import SwiftUI
import VAUCore
import VAUDesignSystem

private struct PresentedRouteSheetItem: Identifiable, Hashable {
    let route: AppRoute
    var id: AppRoute { route }
}

public struct StudentRootShellView<
    DestinationView: View,
    PersonalView: View,
    InboxView: View
>: View {
    @State private var homeStore: HomeStore
    @State private var scheduleStore: ScheduleStore

    private let sessionStore: AppSessionStore
    private let router: AppRouter
    private let sessionKey: String
    private let destinationView: (AppRoute) -> DestinationView
    private let personalTabView: () -> PersonalView
    private let inboxView: () -> InboxView

    public init(
        sessionStore: AppSessionStore,
        router: AppRouter,
        sessionKey: String = "default",
        homeStore: HomeStore = HomeStore(),
        scheduleStore: ScheduleStore = ScheduleStore(),
        @ViewBuilder destinationView: @escaping (AppRoute) -> DestinationView,
        @ViewBuilder personalTabView: @escaping () -> PersonalView,
        @ViewBuilder inboxView: @escaping () -> InboxView
    ) {
        self.sessionStore = sessionStore
        self.router = router
        self.sessionKey = sessionKey
        self._homeStore = State(initialValue: homeStore)
        self._scheduleStore = State(initialValue: scheduleStore)
        self.destinationView = destinationView
        self.personalTabView = personalTabView
        self.inboxView = inboxView
    }

    public var body: some View {
        rootContent
            .vauTheme(sessionStore.theme)
            .environment(
                \.locale,
                Locale(identifier: sessionStore.language == .vi ? "vi_VN" : "en_US")
            )
            .task {
                if sessionStore.sessionState == .launching {
                    await sessionStore.bootstrap()
                }
            }
            .onChange(of: sessionStore.sessionState.isAuthenticated) { wasAuthenticated, isAuthenticated in
                if wasAuthenticated && !isAuthenticated {
                    router.resetAll()
                    homeStore.reset()
                    scheduleStore.reset()
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { sessionStore.isSecurityNoticePresented },
                    set: { presented in
                        if !presented {
                            sessionStore.dismissSecurityNotice()
                        }
                    }
                )
            ) {
                DeviceSecurityNoticeView(
                    findings: sessionStore.securityReport?.findings ?? [],
                    isBlocking: false,
                    language: sessionStore.language,
                    onContinue: {
                        sessionStore.dismissSecurityNotice()
                    }
                )
                .vauTheme(sessionStore.theme)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(
                isPresented: Binding(
                    get: { sessionStore.isProfileConfirmationPresented },
                    set: { presented in
                        if !presented {
                            sessionStore.dismissProfileConfirmation()
                        }
                    }
                )
            ) {
                ProfileConfirmationSheet(
                    language: sessionStore.language,
                    onUpdateNow: {
                        sessionStore.dismissProfileConfirmation()
                        router.presentSheet(.webPortal(.profileConfirmation))
                    },
                    onLater: {
                        sessionStore.dismissProfileConfirmation()
                    }
                )
                .vauTheme(sessionStore.theme)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(
                item: Binding<PresentedRouteSheetItem?>(
                    get: { router.presentedSheet.map(PresentedRouteSheetItem.init(route:)) },
                    set: { router.presentedSheet = $0?.route }
                )
            ) { item in
                NavigationStack {
                    resolvedDestination(for: item.route)
                }
                .vauTheme(sessionStore.theme)
                .environment(
                    \.locale,
                    Locale(identifier: sessionStore.language == .vi ? "vi_VN" : "en_US")
                )
            }
    }

    @ViewBuilder
    private var rootContent: some View {
        switch sessionStore.sessionState {
        case .launching:
            SplashView(language: sessionStore.language)

        case let .securityBlocked(findings):
            DeviceSecurityNoticeView(
                findings: findings,
                isBlocking: true,
                language: sessionStore.language,
                onRetryCheck: {
                    Task {
                        await sessionStore.bootstrap()
                    }
                }
            )

        case .onboarding:
            OnboardingView(
                language: sessionStore.language,
                onSelectLanguage: { language in
                    Task {
                        await sessionStore.setLanguage(language)
                    }
                },
                onComplete: {
                    Task {
                        await sessionStore.completeOnboarding()
                    }
                },
                onEnterDemo: {
                    Task {
                        await sessionStore.enterDemoMode()
                    }
                }
            )

        case .unauthenticated:
            LoginView(sessionStore: sessionStore)

        case let .unsupportedRole(roleName):
            UnsupportedRoleView(
                roleName: roleName,
                language: sessionStore.language,
                onSignOut: {
                    Task {
                        await sessionStore.signOut()
                    }
                },
                onEnterDemo: {
                    Task {
                        await sessionStore.enterDemoMode()
                    }
                }
            )

        case let .sessionExpired(reason):
            SessionExpiredView(
                reason: reason,
                language: sessionStore.language,
                onSignInAgain: {
                    sessionStore.returnToLogin()
                }
            )

        case .authenticated:
            authenticatedTabShell
                .id(sessionKey)
        }
    }

    private var authenticatedTabShell: some View {
        TabView(
            selection: Binding(
                get: { router.selectedTab },
                set: { router.selectedTab = $0 }
            )
        ) {
            Tab(
                sessionStore.localized("tab.home"),
                systemImage: "house",
                value: AppTab.home
            ) {
                NavigationStack(
                    path: Binding(
                        get: { router.homePath },
                        set: { router.homePath = $0 }
                    )
                ) {
                    HomeView(
                        sessionStore: sessionStore,
                        router: router,
                        homeStore: homeStore
                    )
                    .navigationDestination(for: AppRoute.self) { route in
                        resolvedDestination(for: route)
                    }
                }
            }

            Tab(
                sessionStore.localized("tab.schedule"),
                systemImage: "calendar",
                value: AppTab.schedule
            ) {
                NavigationStack(
                    path: Binding(
                        get: { router.schedulePath },
                        set: { router.schedulePath = $0 }
                    )
                ) {
                    ScheduleRootView(
                        sessionStore: sessionStore,
                        router: router,
                        scheduleStore: scheduleStore
                    )
                    .navigationDestination(for: AppRoute.self) { route in
                        resolvedDestination(for: route)
                    }
                }
            }

            Tab(
                sessionStore.localized("tab.personal"),
                systemImage: "person.crop.circle",
                value: AppTab.personal
            ) {
                NavigationStack(
                    path: Binding(
                        get: { router.personalPath },
                        set: { router.personalPath = $0 }
                    )
                ) {
                    personalTabView()
                        .navigationDestination(for: AppRoute.self) { route in
                            resolvedDestination(for: route)
                        }
                }
            }
        }
        .tabViewStyle(.automatic)
        .vauSensoryFeedback(trigger: router.selectedTab, style: .selection)
    }

    @ViewBuilder
    private func resolvedDestination(for route: AppRoute) -> some View {
        switch route {
        case .notificationInbox:
            inboxView()
        default:
            destinationView(route)
        }
    }
}
