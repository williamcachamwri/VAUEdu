import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUStorage

public struct NotificationInboxView: View {
    public enum Segment: String, CaseIterable, Identifiable {
        case notices
        case reminders

        public var id: String { rawValue }
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: NewsStore
    private let language: AppLanguage
    private let platformBridge: (any PlatformBridge)?
    private let onOpenURL: ((URL) -> Void)?
    private let onSelectNewsID: ((String) -> Void)?

    @State private var selectedSegment: Segment = .notices
    @State private var selectionPulse = 0
    @State private var markAllPulse = 0

    public init(
        repository: any StudentDataRepository,
        language: AppLanguage = .vi,
        preferences: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onSelectNewsID: ((String) -> Void)? = nil
    ) {
        self._store = State(
            initialValue: NewsStore(
                repository: repository,
                preferences: preferences,
                platformBridge: platformBridge
            )
        )
        self.language = language
        self.platformBridge = platformBridge
        self.onOpenURL = onOpenURL
        self.onSelectNewsID = onSelectNewsID
    }

    public init(
        store: NewsStore,
        language: AppLanguage = .vi,
        platformBridge: (any PlatformBridge)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onSelectNewsID: ((String) -> Void)? = nil
    ) {
        self._store = State(initialValue: store)
        self.language = language
        self.platformBridge = platformBridge
        self.onOpenURL = onOpenURL
        self.onSelectNewsID = onSelectNewsID
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                segmentControl

                switch selectedSegment {
                case .notices:
                    noticesSegmentBody
                case .reminders:
                    remindersSegmentBody
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L10n.string("inbox.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                if selectedSegment == .notices {
                    Button(L10n.string("inbox.mark_all_read", language: language)) {
                        Task {
                            await store.markAllLoadedAsRead()
                            markAllPulse += 1
                        }
                    }
                    .disabled(store.unreadCount == 0)
                }
            }
        }
        .refreshable {
            switch selectedSegment {
            case .notices:
                await store.reloadFeed()
            case .reminders:
                await store.loadReminders()
            }
        }
        .vauSensoryFeedback(trigger: selectionPulse, style: .selection)
        .vauSensoryFeedback(trigger: markAllPulse, style: .success)
        .task {
            await store.loadInitial()
            await store.loadReminders()
        }
    }

    private var segmentControl: some View {
        let noticesTitle = store.unreadCount > 0
            ? "\(L10n.string("inbox.tab_notices", language: language)) (\(store.unreadCount))"
            : L10n.string("inbox.tab_notices", language: language)
        let remindersTitle = L10n.string("inbox.tab_reminders", language: language)

        return Picker(
            L10n.string("inbox.title", language: language),
            selection: $selectedSegment
        ) {
            Text(noticesTitle).tag(Segment.notices)
            Text(remindersTitle).tag(Segment.reminders)
        }
        .pickerStyle(.segmented)
        .onChange(of: selectedSegment) { _, _ in
            selectionPulse += 1
        }
    }

    @ViewBuilder
    private var noticesSegmentBody: some View {
        if store.isStale, let cachedAt = store.cachedAt {
            StaleDataBanner(
                cachedAt: cachedAt,
                message: L10n.string("common.stale_data_title", language: language),
                refreshTitle: L10n.string("common.refresh", language: language)
            ) {
                Task { await store.reloadFeed() }
            }
        }

        if !store.articles.isEmpty {
            ForEach(store.articles) { article in
                noticeRow(article)
            }
        } else if case .loading = store.loadState {
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<3, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 110, height: 14)
                            VAUSkeletonBlock(height: 18)
                        }
                    }
                }
            }
        } else if case let .failed(message) = store.loadState {
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: message,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.reloadFeed() }
            }
        } else {
            VAUEmptyStateView(
                systemImage: "bell.slash",
                title: L10n.string("common.no_data", language: language)
            )
        }
    }

    @ViewBuilder
    private func noticeRow(_ article: NewsArticleSummary) -> some View {
        let isUnread = !store.isRead(article.id)
        let card = NewsArticleRowCard(
            article: article,
            isUnread: isUnread,
            language: language
        )

        if let onSelectNewsID {
            Button {
                Task { await store.markRead(article.id) }
                onSelectNewsID(article.id)
            } label: {
                card
            }
            .buttonStyle(.obsidianPressable)
            .contextMenu {
                if isUnread {
                    Button {
                        Task { await store.markRead(article.id) }
                    } label: {
                        Label(
                            language == .en ? "Mark as Read" : "Đánh dấu đã đọc",
                            systemImage: "checkmark.circle"
                        )
                    }
                }
            }
        } else {
            NavigationLink {
                NewsDetailView(
                    articleID: article.id,
                    store: store,
                    language: language,
                    platformBridge: platformBridge,
                    onOpenURL: onOpenURL,
                    onSelectNewsID: onSelectNewsID
                )
            } label: {
                card
            }
            .buttonStyle(.obsidianPressable)
            .contextMenu {
                if isUnread {
                    Button {
                        Task { await store.markRead(article.id) }
                    } label: {
                        Label(
                            language == .en ? "Mark as Read" : "Đánh dấu đã đọc",
                            systemImage: "checkmark.circle"
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var remindersSegmentBody: some View {
        remindersControlCard

        if store.isLoadingReminders && store.scheduledReminders.isEmpty {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    VAUSkeletonBlock(width: 160, height: 16)
                    VAUSkeletonBlock(width: 120, height: 14)
                }
            }
        } else if store.scheduledReminders.isEmpty {
            VAUEmptyStateView(
                systemImage: "alarm",
                title: L10n.string("inbox.tab_reminders", language: language),
                message: L10n.string("inbox.empty_reminders", language: language)
            )
        } else {
            ForEach(store.scheduledReminders) { reminder in
                reminderCard(reminder)
            }
        }
    }

    private var remindersControlCard: some View {
        let toggleBinding = Binding<Bool>(
            get: { store.remindersEnabled },
            set: { enabled in
                selectionPulse += 1
                Task { await store.toggleRemindersEnabled(enabled) }
            }
        )

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card, elevated: true) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Toggle(isOn: toggleBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("schedule.reminders_title", language: language))
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)

                        Text(
                            L10n.string(
                                "schedule.reminders_lead",
                                language: language,
                                arguments: ["minutes": "\(store.reminderLeadMinutes)"]
                            )
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                    }
                }
                .tint(palette.accentBlue)

                if store.remindersEnabled {
                    ObsidianDivider()

                    HStack(spacing: VAUSpacing.xs) {
                        ForEach(LocalStudyReminder.supportedLeadMinutes, id: \.self) { minutes in
                            let isSelected = store.reminderLeadMinutes == minutes
                            Button {
                                selectionPulse += 1
                                Task { await store.updateReminderLeadMinutes(minutes) }
                            } label: {
                                Text(
                                    L10n.string(
                                        "schedule.duration_minutes",
                                        language: language,
                                        arguments: ["minutes": "\(minutes)"]
                                    )
                                )
                                .vauTextStyle(.footnoteMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .allowsTightening(true)
                                .foregroundStyle(
                                    isSelected ? palette.accentBlue : palette.secondaryInk
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? palette.subtleBlueFill : palette.surface,
                                    in: Capsule()
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(
                                            isSelected
                                                ? palette.accentBlue.opacity(palette.isDark ? 0.38 : 0.30)
                                                : palette.hairline,
                                            lineWidth: VAURadius.hairline
                                        )
                                }
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
            }
        }
        .animation(
            VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion),
            value: store.remindersEnabled
        )
    }

    private func reminderCard(_ reminder: LocalStudyReminder) -> some View {
        let badgeKey = reminder.isExam ? "schedule.exam_badge" : "schedule.lesson_badge"
        let badgeTone: StatusPillTone = reminder.isExam ? .copper : .blue
        let badgeIcon = reminder.isExam ? "doc.text.fill" : "bell.badge.fill"

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(spacing: VAUSpacing.xs) {
                    StatusPill(
                        L10n.string(badgeKey, language: language),
                        tone: badgeTone,
                        systemImage: badgeIcon,
                        compact: true
                    )

                    if let room = reminder.roomCode, !room.isEmpty {
                        StatusPill(room, tone: .neutral, systemImage: "mappin", compact: true)
                    }

                    Spacer(minLength: VAUSpacing.xs)

                    StatusPill(
                        "-\(reminder.leadMinutes)m",
                        tone: .neutral,
                        compact: true
                    )
                }

                Text(reminder.subjectName)
                    .vauTextStyle(.bodyMedium)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: VAUSpacing.sm) {
                    Label(
                        reminder.classStartDate.formatted(date: .abbreviated, time: .shortened),
                        systemImage: "calendar"
                    )
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                    Spacer(minLength: VAUSpacing.xs)

                    Label(
                        reminder.triggerDate.formatted(date: .omitted, time: .shortened),
                        systemImage: "alarm"
                    )
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.accentBlue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }
}
