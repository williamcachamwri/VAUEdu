import SwiftUI
import VAUCore
import VAUDesignSystem

public struct HomeView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(GradesStore.self) private var grades: GradesStore?
    @Environment(DisciplineResultsFeed.self) private var conduct: DisciplineResultsFeed?
    @Environment(LMSFeed.self) private var lmsFeed: LMSFeed?
    private let scoreTransition: Namespace.ID?
    private enum PassFace: Identifiable {
        case front, qr
        var id: Self { self }
    }
    @State private var presentedFace: PassFace?
    @State private var hasAppeared = false
    @Namespace private var passTransitionNamespace

    private let sessionStore: AppSessionStore
    private let router: AppRouter
    private let homeStore: HomeStore

    public init(
        sessionStore: AppSessionStore,
        router: AppRouter,
        homeStore: HomeStore,
        scoreTransition: Namespace.ID? = nil
    ) {
        self.sessionStore = sessionStore
        self.router = router
        self.homeStore = homeStore
        self.scoreTransition = scoreTransition
        // A previously loaded tab must not hide its content while revalidating.
        self._hasAppeared = State(initialValue: homeStore.lastUpdatedAt != nil)
    }

    public var body: some View {
        VAURefreshScrollView(language: sessionStore.language, onRefresh: {
            await reloadHome(isRefresh: true)
        }) {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                homeHeader
                    .padding(.bottom, -VAUSpacing.sm)

                if let staleDate = homeStore.staleCachedAt {
                    StaleDataBanner(
                        cachedAt: staleDate,
                        message: sessionStore.localized("common.stale_data_title"),
                        refreshTitle: sessionStore.localized("common.refresh"),
                        isRefreshing: homeStore.isRefreshing
                    ) {
                        Task {
                            await reloadHome(isRefresh: true)
                        }
                    }
                }

                if homeStore.isLoading {
                    loadingPlaceholder
                } else if let errorMessage = homeStore.errorMessage,
                          homeStore.summaryProfile == nil,
                          homeStore.latestNotices.isEmpty
                {
                    VAUErrorRetryView(
                        title: sessionStore.localized("common.error"),
                        message: errorMessage,
                        retryTitle: sessionStore.localized("common.retry")
                    ) {
                        Task {
                            await reloadHome(isRefresh: false)
                        }
                    }
                } else {
                    if let profile = resolvedSummaryProfile {
                        studentCardSection(profile)
                            .vauEntrance(visible: hasAppeared, index: 0)
                    }

                    liveClassSection
                        .vauEntrance(visible: hasAppeared, index: 1)

                    if let grades, let conduct {
                        HomeScores(grades: grades, conduct: conduct, language: sessionStore.language,
                                   visible: hasAppeared, transition: scoreTransition, onSelect: router.openHomeScore)
                            .vauEntrance(visible: hasAppeared, index: 2)
                    }

                    if let lmsFeed {
                        HomeLMSProgressCard(
                            feed: lmsFeed,
                            language: sessionStore.language,
                            visible: hasAppeared,
                            transition: scoreTransition,
                            onOpenHub: {
                                lmsFeed.requestedHubTab = nil
                                lmsFeed.requestedTaskFilterRaw = nil
                                router.openHomeLMS()
                            },
                            onOpenHubTarget: { tab, filterRaw in
                                lmsFeed.requestedHubTab = tab
                                lmsFeed.requestedTaskFilterRaw = filterRaw
                                router.openHomeLMS()
                            },
                            onOpenCourse: { courseCode in
                                router.openHomeLMS(courseID: courseCode)
                            }
                        )
                        .vauEntrance(visible: hasAppeared, index: 3)
                    }

                    if homeStore.pendingSurveysCount > 0 {
                        pendingSurveyCallout
                            .vauEntrance(visible: hasAppeared, index: 4)
                    }

                    utilitiesSection
                        .vauEntrance(visible: hasAppeared, index: 5)

                    latestNoticesSection
                        .vauEntrance(visible: hasAppeared, index: 6)

                    if let lmsFeed {
                        HomeLMSCoursesSection(
                            feed: lmsFeed,
                            language: sessionStore.language,
                            onOpenCourse: { courseCode in
                                router.openHomeLMS(courseID: courseCode)
                            },
                            onOpenAll: {
                                lmsFeed.requestedHubTab = .courses
                                lmsFeed.requestedTaskFilterRaw = nil
                                router.openHomeLMS()
                            }
                        )
                        .vauEntrance(visible: hasAppeared, index: 7)
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .padding(.top, VAUSpacing.sm)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .task(id: reloadIdentity) {
            await reloadHome(isRefresh: false)
            hasAppeared = true
        }
        .task {
            // Recompute countdown minutes periodically without issuing network calls.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                homeStore.recomputeLiveStatus(
                    at: Date(),
                    bellSchedule: sessionStore.preferences.fallbackBellSchedule
                )
            }
        }
        .sheet(item: $presentedFace) { face in
            if let profile = resolvedSummaryProfile {
                passSheetView(for: profile, face: face)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var reloadIdentity: String {
        "\(sessionStore.sessionGeneration)-\(sessionStore.language.rawValue)-\(sessionStore.currentIdentity?.accountID ?? "")"
    }

    private var resolvedSummaryProfile: StudentSummaryProfile? {
        if let loaded = homeStore.summaryProfile {
            return loaded
        }
        guard let identity = sessionStore.currentIdentity else {
            return nil
        }
        return StudentSummaryProfile(
            studentCode: identity.studentCode,
            fullName: identity.fullName,
            className: "--",
            major: sessionStore.localized("brand.school_name"),
            faculty: sessionStore.localized("brand.ministry")
        )
    }

    private var homeHeader: some View {
        let displayName = homeStore.summaryProfile?.fullName
            ?? sessionStore.currentIdentity?.fullName
            ?? sessionStore.localized("brand.short_name")

        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            HStack(alignment: .center, spacing: VAUSpacing.xs) {
                VAUSchoolLogo(height: 26)

                ViewThatFits(in: .horizontal) {
                    Text(formattedTodayLine).fixedSize()
                    Text(Date.now, format: .dateTime.day().month(.twoDigits)).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .font(VAUType.code)
                .foregroundStyle(palette.secondaryInk)

                Spacer(minLength: VAUSpacing.xs)

                inboxBellButton

                Button {
                    router.selectedTab = .personal
                } label: {
                    StudentAvatarView(
                        imageData: homeStore.avatarData,
                        fullName: displayName,
                        size: 36
                    )
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(sessionStore.localized("tab.personal"))
            }

            Text(sessionStore.localized(
                "home.greeting", arguments: ["name": shortGreetingName(from: displayName)]
            ))
            .vauTextStyle(.display)
            .foregroundStyle(palette.primaryInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
        }
    }

    private var formattedTodayLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: sessionStore.language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = sessionStore.language == .vi ? "EEE, dd/MM" : "EEE, MMM d"
        let raw = formatter.string(from: Date())
        guard let first = raw.first else { return raw }
        return first.uppercased() + raw.dropFirst()
    }

    private var inboxBellButton: some View {
        Button {
            router.openRoute(.notificationInbox)
        } label: {
            ZStack(alignment: .topTrailing) {
                VAUIcon(AppRoute.notificationInbox.navigationSymbol)
                    .symbolVariant(sessionStore.unreadNoticeCount > 0 ? .fill : .none)
                    .font(.system(size: 17))
                    .foregroundStyle(sessionStore.unreadNoticeCount > 0 ? palette.accentBlue : palette.secondaryInk)
                    .frame(width: 36, height: 36)
                    .background(palette.surface, in: Circle())
                    .overlay {
                        Circle().strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    }

                if sessionStore.unreadNoticeCount > 0 {
                    Text(sessionStore.unreadNoticeCount > 9 ? "9+" : "\(sessionStore.unreadNoticeCount)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(palette.danger, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                        .offset(x: 4, y: -3)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityLabel(sessionStore.localized("inbox.title"))
    }

    private var liveClassSection: some View {
        LiveClassCountdownCard(
            status: homeStore.liveStatus,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            language: sessionStore.language,
            onOpenRoom: { roomCode in
                router.openCampusRoom(roomCode)
            },
            onOpenLMS: { courseID in
                router.openPortal(.lms(courseID: courseID))
            },
            onOpenSchedule: {
                router.selectedTab = .schedule
            }
        )
    }

    @ViewBuilder
    private func studentCardSection(_ profile: StudentSummaryProfile) -> some View {
        let preview = StudentIDCardPreview(
            profile: profile,
            avatarData: homeStore.avatarData,
            language: sessionStore.language,
            isPresented: presentedFace != nil,
            onOpenQR: { presentedFace = .qr }
        ) {
            presentedFace = .front
        }

        #if os(iOS)
        preview.matchedTransitionSource(id: "student-id-card", in: passTransitionNamespace)
        #else
        preview
        #endif
    }

    @ViewBuilder
    private func passSheetView(for profile: StudentSummaryProfile, face: PassFace) -> some View {
        let passView = StudentIDPassView(
            profile: profile,
            avatarData: homeStore.avatarData,
            language: sessionStore.language,
            platformBridge: sessionStore.platformBridge,
            initiallyShowingQR: face == .qr
        )
        #if os(iOS)
        if reduceMotion {
            passView.presentationDragIndicator(.visible)
        } else {
            passView
                .navigationTransition(.zoom(sourceID: "student-id-card", in: passTransitionNamespace))
                .presentationDragIndicator(.visible)
        }
        #else
        passView
        #endif
    }

    private var pendingSurveyCallout: some View {
        Button {
            router.openRoute(.surveys)
        } label: {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                HStack(spacing: VAUSpacing.sm) {
                    VAUIcon(AppRoute.surveys.navigationSymbol, role: .row)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            sessionStore.language == .en
                                ? "\(homeStore.pendingSurveysCount) Pending Survey\(homeStore.pendingSurveysCount == 1 ? "" : "s")"
                                : "Còn \(homeStore.pendingSurveysCount) phiếu khảo sát chưa làm"
                        )
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.primaryInk)

                        Text(
                            sessionStore.language == .en
                                ? "Tap to fill or auto-complete now"
                                : "Chạm để điền hoặc tự động làm ngay"
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                    }

                    Spacer(minLength: 0)

                    VAUIcon("arrow.up.right")
                        .font(VAUType.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private var utilitiesSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            SectionHeader(sessionStore.localized("home.utilities_title"))

            UtilitiesGridView(language: sessionStore.language) { route in
                router.openRoute(route)
            }
        }
    }

    private var latestNoticesSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            SectionHeader(
                sessionStore.localized("home.latest_notices"),
                actionTitle: sessionStore.localized("home.view_all")
            ) {
                router.openRoute(.news)
            }

            if homeStore.latestNotices.isEmpty {
                ObsidianCard {
                    Text(sessionStore.localized("common.no_data"))
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                }
            } else {
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(homeStore.latestNotices.enumerated()), id: \.element.id) { index, notice in
                            if index > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            noticeRow(notice)
                        }
                    }
                }
            }
        }
    }

    private func noticeRow(_ notice: NewsArticleSummary) -> some View {
        let isUnread = !sessionStore.preferences.readNewsIDs.contains(notice.id)
        return Button {
            Task {
                await sessionStore.markNoticeAsRead(
                    notice.id,
                    knownArticleIDs: homeStore.latestNotices.map(\.id)
                )
            }
            router.openRoute(.newsDetail(articleID: notice.id))
        } label: {
            HStack(alignment: .top, spacing: VAUSpacing.sm) {
                Circle()
                    .fill(isUnread ? palette.accentBlue : palette.hairline)
                    .frame(width: 6, height: 6)
                    .padding(.top, 7)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    HStack(spacing: VAUSpacing.xs) {
                        if let categoryName = notice.categoryName, !categoryName.isEmpty {
                            Text(categoryName)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        Spacer(minLength: VAUSpacing.xs)
                        Text(formatNoticeDate(notice.publishedAt))
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Text(notice.title)
                        .vauTextStyle(isUnread ? .bodyMedium : .subheadline)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VAUIcon.disclosure
                    .padding(.top, 4)
            }
            .padding(VAUSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
    }

    private var loadingPlaceholder: some View {
        VStack(spacing: VAUSpacing.md) {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 110, height: 14)
                    VAUSkeletonBlock(height: 22)
                    VAUSkeletonBlock(width: 180, height: 14)
                }
            }
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 140, height: 14)
                    VAUSkeletonBlock(width: 210, height: 20)
                    VAUSkeletonBlock(width: 160, height: 14)
                }
            }
        }
    }

    private func reloadHome(isRefresh: Bool) async {
        async let scores: Void = refreshScores(ifRequested: isRefresh)
        await homeStore.load(
            repository: sessionStore.activeRepository,
            language: sessionStore.language,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            now: Date(),
            isRefresh: isRefresh
        )
        let noticeIDs = homeStore.latestNotices.map(\.id)
        if !noticeIDs.isEmpty {
            await sessionStore.refreshUnreadNoticeCount(articleIDs: noticeIDs)
        }
        await scores
    }

    private func refreshScores(ifRequested requested: Bool) async {
        guard requested else { return }
        async let transcript: Void = refreshGrades(grades)
        async let discipline: Void = refreshConduct(conduct)
        async let lms: Void = refreshLMS(lmsFeed)
        _ = await (transcript, discipline, lms)
    }

    private func refreshGrades(_ store: GradesStore?) async {
        await store?.load(forceRefresh: true)
    }

    private func refreshConduct(_ feed: DisciplineResultsFeed?) async {
        _ = try? await feed?.load(force: true)
    }

    private func refreshLMS(_ feed: LMSFeed?) async {
        _ = await feed?.load(force: true)
    }

    private func shortGreetingName(from fullName: String) -> String {
        let parts = fullName.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2 else { return fullName }
        return parts.suffix(2).joined(separator: " ")
    }

    private func formatNoticeDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: sessionStore.language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.string(from: date)
    }
}
