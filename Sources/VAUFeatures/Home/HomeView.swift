import SwiftUI
import VAUCore
import VAUDesignSystem

public struct HomeView: View {
    @Environment(\.vauPalette) private var palette
    @State private var isStudentPassPresented = false
    @State private var hasAppeared = false
    @Namespace private var passTransitionNamespace

    private let sessionStore: AppSessionStore
    private let router: AppRouter
    private let homeStore: HomeStore

    public init(
        sessionStore: AppSessionStore,
        router: AppRouter,
        homeStore: HomeStore
    ) {
        self.sessionStore = sessionStore
        self.router = router
        self.homeStore = homeStore
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.sectionGap) {
                editorialMasthead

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
                    liveClassSection
                        .vauEntrance(visible: hasAppeared, index: 0)

                    if let profile = resolvedSummaryProfile {
                        studentCardSection(profile)
                            .vauEntrance(visible: hasAppeared, index: 1)
                    }

                    utilitiesSection
                        .vauEntrance(visible: hasAppeared, index: 2)

                    latestNoticesSection
                        .vauEntrance(visible: hasAppeared, index: 3)
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.sm)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .refreshable {
            await reloadHome(isRefresh: true)
        }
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
        .sheet(isPresented: $isStudentPassPresented) {
            if let profile = resolvedSummaryProfile {
                passSheetView(for: profile)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var reloadIdentity: String {
        "\(sessionStore.isDemoMode)-\(sessionStore.language.rawValue)-\(sessionStore.currentIdentity?.accountID ?? "")"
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

    private var editorialMasthead: some View {
        let displayName = homeStore.summaryProfile?.fullName
            ?? sessionStore.currentIdentity?.fullName
            ?? sessionStore.localized("brand.short_name")

        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack(alignment: .center, spacing: VAUSpacing.xs) {
                VAUCrestMark()
                    .fill(palette.accentCopper)
                    .frame(width: 17, height: 17)
                    .accessibilityHidden(true)

                Text(editorialDateStamp)
                    .font(VAUType.code)
                    .tracking(1.1)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .allowsTightening(true)

                Spacer(minLength: VAUSpacing.xs)

                if sessionStore.isDemoMode {
                    StatusPill(
                        sessionStore.localized("common.demo_badge"),
                        tone: .copper,
                        compact: true
                    )
                }

                inboxBellButton
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(
                    sessionStore.localized(
                        "home.greeting",
                        arguments: ["name": shortGreetingName(from: displayName)]
                    )
                )
                .font(.system(.title, design: .default, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                .allowsTightening(true)

                if let profile = homeStore.summaryProfile {
                    HStack(spacing: VAUSpacing.xs) {
                        Text(profile.trimmedStudentCode)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentCopper)
                            .fixedSize(horizontal: true, vertical: false)

                        Text("·")
                            .foregroundStyle(palette.tertiaryInk)

                        Text(profile.className)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                } else {
                    Text(sessionStore.localized("brand.school_name"))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
    }

    private var editorialDateStamp: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: sessionStore.language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = sessionStore.language == .vi ? "EEEE · dd 'THG' MM" : "EEE · dd MMM"
        return formatter.string(from: Date()).uppercased()
    }

    private var inboxBellButton: some View {
        Button {
            router.openRoute(.notificationInbox)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bell")
                    .font(VAUType.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryInk)
                    .frame(width: 38, height: 38)
                    .vauFloatingGlass(in: Circle(), interactive: true)

                if sessionStore.unreadNoticeCount > 0 {
                    Text(sessionStore.unreadNoticeCount > 9 ? "9+" : "\(sessionStore.unreadNoticeCount)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color.white)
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
            language: sessionStore.language
        ) {
            isStudentPassPresented = true
        }

        #if os(iOS)
        preview.matchedTransitionSource(id: "student-id-card", in: passTransitionNamespace)
        #else
        preview
        #endif
    }

    @ViewBuilder
    private func passSheetView(for profile: StudentSummaryProfile) -> some View {
        let passView = StudentIDPassView(
            profile: profile,
            language: sessionStore.language,
            platformBridge: sessionStore.platformBridge
        )
        #if os(iOS)
        passView
            .navigationTransition(.zoom(sourceID: "student-id-card", in: passTransitionNamespace))
            .presentationDragIndicator(.visible)
        #else
        passView
        #endif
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
                    .fill(isUnread ? palette.accentCopper : palette.hairline)
                    .frame(width: 6, height: 6)
                    .padding(.top, 7)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    HStack(spacing: VAUSpacing.xs) {
                        if let categoryName = notice.categoryName, !categoryName.isEmpty {
                            Text(categoryName)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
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

                    if let excerpt = notice.excerpt, !excerpt.isEmpty {
                        Text(excerpt)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(VAUType.footnote)
                    .foregroundStyle(palette.tertiaryInk)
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
                    VAUSkeletonBlock(width: 110, height: 22, cornerRadius: VAURadius.pill)
                    VAUSkeletonBlock(height: 24)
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
