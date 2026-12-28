import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking
#if os(iOS)
import WidgetKit
#endif

private struct PresentedRouteSheetItem: Identifiable, Hashable {
    let route: AppRoute
    var id: AppRoute { route }
}

public struct StudentRootShellView<
    DestinationView: View,
    PersonalView: View,
    InboxView: View
>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var scoreTransition
    @State private var returnedFromSession = false
    @State private var showingLaunch: Bool
    @State private var homeStore: HomeStore
    @State private var scheduleStore: ScheduleStore
    @State private var lastExamNotificationSyncAt: Date?

    private let sessionStore: AppSessionStore
    private let router: AppRouter
    private let sessionKey: String
    private let lmsFeed: LMSFeed?
    private let destinationView: (AppRoute) -> DestinationView
    private let personalTabView: () -> PersonalView
    private let inboxView: () -> InboxView

    public init(
        sessionStore: AppSessionStore,
        router: AppRouter,
        sessionKey: String = "default",
        homeStore: HomeStore = HomeStore(),
        scheduleStore: ScheduleStore = ScheduleStore(),
        lmsFeed: LMSFeed? = nil,
        @ViewBuilder destinationView: @escaping (AppRoute) -> DestinationView,
        @ViewBuilder personalTabView: @escaping () -> PersonalView,
        @ViewBuilder inboxView: @escaping () -> InboxView
    ) {
        self._showingLaunch = State(initialValue: sessionStore.sessionState == .launching)
        self.sessionStore = sessionStore
        self.router = router
        self.sessionKey = sessionKey
        self._homeStore = State(initialValue: homeStore)
        self._scheduleStore = State(initialValue: scheduleStore)
        self.lmsFeed = lmsFeed
        self.destinationView = destinationView
        self.personalTabView = personalTabView
        self.inboxView = inboxView
    }

    public var body: some View {
        ZStack {
            if showingLaunch || sessionStore.sessionState == .launching {
                SplashView(language: sessionStore.language)
                    .transition(reduceMotion ? .opacity : SplashView.departure)
                    .zIndex(2)
            } else {
                rootContent.disabled(sessionStore.isSigningOut)
            }
        }
            .onChange(of: sessionStore.isSigningOut) { _, started in
                if started { returnedFromSession = true }
            }
            .animation(sessionStore.sessionState.isAuthenticated && !reduceMotion
                       ? .smooth(duration: 0.58) : nil, value: sessionStore.sessionState.isAuthenticated)
            .sensoryFeedback(.success, trigger: sessionStore.sessionState.isAuthenticated) { !$0 && $1 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: sessionStore.sessionState == .onboarding)
            .vauTheme(sessionStore.theme)
            .environment(
                \.locale,
                Locale(identifier: sessionStore.language == .vi ? "vi_VN" : "en_US")
            )
            .task {
                if sessionStore.sessionState == .launching { await sessionStore.bootstrap() }
            }
            .task {
                guard showingLaunch else { return }
                if !reduceMotion { try? await Task.sleep(for: .seconds(SplashView.duration)) }
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : VAUAnimation.smooth) { showingLaunch = false }
            }
            #if os(iOS)
            .onChange(of: homeStore.widgetUpdate, initial: true) { _, date in
                if let date { publish(homeStore.scheduleEntries, at: date) }
            }
            .onChange(of: scheduleStore.widgetUpdate, initial: true) { _, date in
                if let date { publish(scheduleStore.entries, at: date) }
            }
            .onChange(of: lmsFeed?.widgetUpdate, initial: true) { _, date in
                if date != nil { republishLatestWidgetAgenda(forceReload: true) }
            }
            .onChange(of: sessionStore.language) { _, _ in
                republishLatestWidgetAgenda()
            }
            .onChange(of: sessionStore.preferences.fallbackBellSchedule) { _, _ in
                republishLatestWidgetAgenda()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    republishLatestWidgetAgenda(forceReload: true)
                    if sessionStore.sessionState.isAuthenticated {
                        if let lmsFeed {
                            Task { _ = await lmsFeed.load(force: false) }
                        }
                        Task { await syncExamPortalNotificationsIfDue() }
                    }
                }
            }
            .onChange(of: sessionStore.sessionState, initial: true) { _, state in
                if !state.isAuthenticated && state != .launching { updateWidget(nil) }
            }
            #endif
            .onChange(of: router.pendingNotificationTarget, initial: true) { _, _ in
                deliverPendingNotificationIfReady()
            }
            .onChange(of: showingLaunch) { _, _ in
                deliverPendingNotificationIfReady()
            }
            .onChange(of: sessionStore.sessionState.isAuthenticated) { wasAuthenticated, isAuthenticated in
                if isAuthenticated {
                    deliverPendingNotificationIfReady()
                    Task { await syncExamPortalNotificationsIfDue() }
                } else if wasAuthenticated {
                    router.resetAll()
                    homeStore.reset()
                    scheduleStore.reset()
                    lastExamNotificationSyncAt = nil
                    Task { await sessionStore.platformBridge.cancelAllExamPortalReminders() }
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
                    get: { !showingLaunch && sessionStore.isProfileConfirmationPresented },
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
                        sessionStore.snoozeProfileConfirmation()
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

    #if os(iOS)
    private func republishLatestWidgetAgenda(forceReload: Bool = false) {
        guard sessionStore.sessionState.isAuthenticated else { return }
        if let date = scheduleStore.widgetUpdate, !scheduleStore.entries.isEmpty {
            publish(scheduleStore.entries, at: date, forceReload: forceReload)
        } else if let date = homeStore.widgetUpdate {
            publish(homeStore.scheduleEntries, at: date, forceReload: forceReload)
        } else if lmsFeed?.overview != nil {
            publish([], at: Date(), forceReload: forceReload)
        }
    }

    private func publish(_ entries: [ScheduleEntry], at date: Date, forceReload: Bool = false) {
        guard sessionStore.sessionState.isAuthenticated else { return }
        let lmsSnapshot = lmsFeed?.overview.map { WidgetAgenda.LMSSnapshot(from: $0, now: date) }
        updateWidget(
            WidgetAgenda(
                entries: entries,
                bells: sessionStore.preferences.fallbackBellSchedule,
                language: sessionStore.language,
                date: date,
                lms: lmsSnapshot
            ),
            forceReload: forceReload
        )
    }

    private func updateWidget(_ agenda: WidgetAgenda?, forceReload: Bool = false) {
        Task {
            let changed = await WidgetAgendaStore.shared.replace(with: agenda)
            if changed || forceReload {
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetAgenda.kind)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
    #endif

    private func deliverPendingNotificationIfReady() {
        guard !showingLaunch,
              sessionStore.sessionState.isAuthenticated,
              router.pendingNotificationTarget != nil
        else { return }
        router.consumePendingNotification(lmsFeed: lmsFeed)
    }

    private func syncExamPortalNotificationsIfDue() async {
        guard sessionStore.sessionState.isAuthenticated else { return }
        let now = Date()
        if let last = lastExamNotificationSyncAt, now.timeIntervalSince(last) < 1200 {
            return
        }
        let snapshot = await sessionStore.preferencesStore.loadSnapshot()
        let enabled = snapshot.studyRemindersEnabled || snapshot.lmsDeadlineRemindersEnabled
        guard enabled else { return }
        lastExamNotificationSyncAt = now

        let bridge = sessionStore.platformBridge
        let endpoints = NativePortalEndpoints(
            environment: sessionStore.environment,
            cookieProvider: { scope, force in
                try await bridge.acquirePortalCookieHeader(for: scope, forceRefresh: force)
            }
        )
        guard let overview = try? await endpoints.fetchExamPortalOverview() else { return }

        let scheduled = overview.buildUpcomingExamAndRegistrationReminders(
            enabled: enabled,
            leadMinutes: snapshot.reminderLeadMinutes,
            now: now
        )
        try? await bridge.syncExamPortalReminders(scheduled)

        let account = (sessionStore.currentIdentity?.studentCode ?? sessionStore.rememberedUsername ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !account.isEmpty {
            let previous = await sessionStore.preferencesStore.loadKnownExamOpenPeriodIDs(forAccount: account)
            let (openAlerts, updated) = overview.detectNewOpenExamRegistrationAlerts(
                previousKnownIDs: previous,
                enabled: enabled,
                now: now
            )
            await sessionStore.preferencesStore.saveKnownExamOpenPeriodIDs(updated, forAccount: account)

            let previousStatuses = await sessionStore.preferencesStore.loadKnownExamStatuses(forAccount: account)
            let (statusAlerts, updatedStatuses) = overview.detectExamStatusChangeAlerts(
                previousStatuses: previousStatuses,
                enabled: enabled,
                now: now
            )
            await sessionStore.preferencesStore.saveKnownExamStatuses(updatedStatuses, forAccount: account)

            let combinedAlerts = openAlerts + statusAlerts
            if !combinedAlerts.isEmpty {
                try? await bridge.postImmediateExamPortalNotifications(combinedAlerts)
            }
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        switch sessionStore.sessionState {
        case .launching:
            EmptyView()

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
                }
            )

        case .unauthenticated:
            LoginView(sessionStore: sessionStore, animateEntrance: !returnedFromSession)
                .transition(.opacity)

        case let .unsupportedRole(roleName):
            UnsupportedRoleView(
                roleName: roleName,
                language: sessionStore.language,
                onSignOut: {
                    Task {
                        await sessionStore.signOut()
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
                .transition(reduceMotion ? .identity : .asymmetric(
                    insertion: .modifier(active: WindowReveal(open: 0), identity: WindowReveal(open: 1)),
                    removal: .identity
                ))
                .zIndex(1)
        }
    }

    private var authenticatedTabShell: some View {
        TabView(selection: Binding(get: { router.selectedTab }, set: { router.selectedTab = $0 })) {
            ForEach(AppTab.allCases) { tab in
                NavigationStack(path: Binding(
                    get: { router.path(for: tab) },
                    set: { router.setPath($0, for: tab) }
                )) {
                    tabRoot(tab)
                        .navigationDestination(for: AppRoute.self) { route in
                            let destination = resolvedDestination(for: route)
                            #if os(iOS)
                            if tab == .home, router.homeScoreSource == route, !reduceMotion {
                                destination.navigationTransition(.zoom(sourceID: route, in: scoreTransition))
                            } else {
                                destination
                            }
                            #else
                            destination
                            #endif
                        }
                }
                .tabItem {
                    Label(sessionStore.localized("tab." + tab.rawValue), systemImage: icon(tab))
                        .symbolVariant(router.selectedTab == tab ? .fill : .none)
                }
                .tag(tab)
                #if os(iOS)
                .toolbarVisibility(router.path(for: tab).isEmpty ? .visible : .hidden, for: .tabBar)
                #endif
            }
        }
        #if os(iOS)
        .tabBarMinimizeBehavior(.onScrollDown)
        #endif
        .vauSensoryFeedback(trigger: router.selectedTab, style: .selection)
    }

    @ViewBuilder
    private func tabRoot(_ tab: AppTab) -> some View {
        switch tab {
        case .home:
            HomeView(sessionStore: sessionStore, router: router, homeStore: homeStore,
                     scoreTransition: scoreTransition)
        case .schedule:
            ScheduleRootView(sessionStore: sessionStore, router: router, scheduleStore: scheduleStore)
        case .personal:
            personalTabView()
        }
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

    private func icon(_ tab: AppTab) -> String {
        switch tab {
        case .home: "airplane"
        case .schedule: "calendar"
        case .personal: "person"
        }
    }
}

/// Expand an aircraft window from the sign-in illustration.
/// Its final bounds extend beyond every corner, including in landscape.
private struct WindowReveal: ViewModifier, Animatable {
    var open: CGFloat
    nonisolated var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(0.96 + 0.04 * open)
            .mask {
                GeometryReader { proxy in
                    let size = proxy.size
                    let diameter = max(size.width, size.height) * 1.7 * open
                    RoundedRectangle(cornerRadius: diameter * 0.28)
                        .frame(width: diameter * 0.8, height: diameter)
                        .position(x: size.width / 2, y: size.height * (0.23 + open * 0.27))
                }
                .ignoresSafeArea()
            }
    }
}
