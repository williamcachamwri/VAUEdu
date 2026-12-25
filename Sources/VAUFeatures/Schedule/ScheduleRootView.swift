import SwiftUI
import VAUCore
import VAUDesignSystem

public struct ScheduleRootView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LMSFeed.self) private var lmsFeed: LMSFeed?
    @State private var selectedEntry: ScheduleEntry?
    @State private var isSemesterSheetPresented = false
    @State private var isRemindersSheetPresented = false

    private let sessionStore: AppSessionStore
    private let router: AppRouter
    private let scheduleStore: ScheduleStore

    public init(
        sessionStore: AppSessionStore,
        router: AppRouter,
        scheduleStore: ScheduleStore
    ) {
        self.sessionStore = sessionStore
        self.router = router
        self.scheduleStore = scheduleStore
    }

    public var body: some View {
        VAURefreshScrollView(language: sessionStore.language, onRefresh: {
            await reload(isRefresh: true)
        }) {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ScheduleToolbar(
                    language: sessionStore.language, semester: scheduleStore.selectedSemester?.name,
                    mode: scheduleStore.viewMode, reminders: sessionStore.preferences.studyRemindersEnabled,
                    leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                    showReminders: { isRemindersSheetPresented = true },
                    showFullSemester: { router.openRoute(.semesterProgressSchedule) },
                    showSemesters: { isSemesterSheetPresented = true },
                    changeMode: changeMode
                )
                .disabled(scheduleStore.isLoading)

                if let staleDate = scheduleStore.staleCachedAt {
                    StaleDataBanner(
                        cachedAt: staleDate,
                        message: sessionStore.localized("common.stale_data_title"),
                        refreshTitle: sessionStore.localized("common.refresh"),
                        isRefreshing: scheduleStore.isRefreshing
                    ) {
                        Task {
                            await reload(isRefresh: true)
                        }
                    }
                }

                if scheduleStore.isLoading {
                    loadingPlaceholder
                } else if let errorMessage = scheduleStore.errorMessage, scheduleStore.entries.isEmpty {
                    VAUErrorRetryView(
                        title: sessionStore.localized("common.error"),
                        message: errorMessage,
                        retryTitle: sessionStore.localized("common.retry")
                    ) {
                        Task {
                            await loadInitial()
                        }
                    }
                } else {
                    scheduleContent
                        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: scheduleStore.viewMode)
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task(id: reloadIdentity) {
            await loadInitial()
            await consumeRequestedScheduleDateIfNeeded()
        }
        .onChange(of: router.requestedScheduleDate) { _, _ in
            Task { await consumeRequestedScheduleDateIfNeeded() }
        }
        .sheet(item: $selectedEntry) { entry in
            ScheduleDetailSheet(
                entry: entry,
                bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                language: sessionStore.language,
                onOpenRoom: { room in
                    router.openCampusRoom(room)
                },
                onOpenLMS: { courseID in
                    router.openPortal(.lms(courseID: courseID))
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $isSemesterSheetPresented) {
            semesterPickerSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $isRemindersSheetPresented) {
            remindersConfigSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .vauSensoryFeedback(trigger: scheduleStore.viewMode, style: .selection)
    }

    private var reloadIdentity: String {
        "\(sessionStore.sessionGeneration)-\(sessionStore.language.rawValue)-\(sessionStore.currentIdentity?.accountID ?? "")"
    }

    private func changeMode(_ mode: ScheduleStore.ViewMode) {
        Task {
            await scheduleStore.setViewMode(
                mode, repository: sessionStore.activeRepository, language: sessionStore.language,
                bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                platformBridge: sessionStore.platformBridge
            )
        }
    }

    private var scheduleLMSDeadlines: [LMSDeadlineItem] {
        (lmsFeed?.overview?.allDeadlines() ?? []).filter { $0.kind != .attendance }
    }

    private var scheduleContent: some View {
        SchedulePage(
            store: scheduleStore,
            mode: scheduleStore.viewMode,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            language: sessionStore.language,
            lmsDeadlines: scheduleLMSDeadlines,
            select: { date in
                Task {
                    await scheduleStore.selectDate(
                        date, repository: sessionStore.activeRepository, language: sessionStore.language,
                        bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                        remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                        leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                        platformBridge: sessionStore.platformBridge
                    )
                }
            },
            shift: shift,
            today: {
                Task {
                    await scheduleStore.jumpToToday(
                        repository: sessionStore.activeRepository, language: sessionStore.language,
                        bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                        remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                        leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                        platformBridge: sessionStore.platformBridge
                    )
                }
            },
            open: { selectedEntry = $0 },
            room: { router.openCampusRoom($0) },
            lms: { router.openPortal(.lms(courseID: $0)) },
            openLMSDeadline: { deadline in
                if let courseRef = deadline.courseCode ?? deadline.courseID.map(String.init) {
                    router.openPortal(.lms(courseID: courseRef))
                } else {
                    lmsFeed?.requestedHubTab = .tasks
                    lmsFeed?.requestedTaskFilterRaw = deadline.isCompleted ? "submittedOnTime" : "pending"
                    router.openPortal(.lms(courseID: nil))
                }
            }
        )
    }

    private func consumeRequestedScheduleDateIfNeeded() async {
        guard let requestedDate = router.requestedScheduleDate else { return }
        router.requestedScheduleDate = nil
        await scheduleStore.selectDate(
            requestedDate,
            repository: sessionStore.activeRepository,
            language: sessionStore.language,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
            platformBridge: sessionStore.platformBridge
        )
    }

    private func shift(_ step: Int) {
        Task {
            let prefs = sessionStore.preferences
            switch scheduleStore.viewMode {
            case .week:
                await scheduleStore.shiftWeek(
                    by: step, repository: sessionStore.activeRepository, language: sessionStore.language,
                    bellSchedule: prefs.fallbackBellSchedule, remindersEnabled: prefs.studyRemindersEnabled,
                    leadMinutes: prefs.reminderLeadMinutes, platformBridge: sessionStore.platformBridge
                )
            case .month:
                await scheduleStore.shiftMonth(
                    by: step, repository: sessionStore.activeRepository, language: sessionStore.language,
                    bellSchedule: prefs.fallbackBellSchedule, remindersEnabled: prefs.studyRemindersEnabled,
                    leadMinutes: prefs.reminderLeadMinutes, platformBridge: sessionStore.platformBridge
                )
            }
        }
    }

    private var semesterPickerSheet: some View {
        NavigationStack {
            ScrollView {
                ObsidianCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(scheduleStore.semesters.enumerated()), id: \.element.id) { index, semester in
                            if index > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            let isSelected = scheduleStore.selectedSemester?.id == semester.id
                            Button {
                                isSemesterSheetPresented = false
                                Task {
                                    await scheduleStore.selectSemester(
                                        semester,
                                        repository: sessionStore.activeRepository,
                                        language: sessionStore.language,
                                        bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                                        remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                                        leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                                        platformBridge: sessionStore.platformBridge
                                    )
                                }
                            } label: {
                                HStack(spacing: VAUSpacing.sm) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(semester.name)
                                            .vauTextStyle(.bodyMedium)
                                            .foregroundStyle(palette.primaryInk)
                                            .lineLimit(2)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if !semester.academicYear.isEmpty {
                                            Text(semester.academicYear)
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.secondaryInk)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: VAUSpacing.xs)
                                    if semester.isActive {
                                        StatusPill(
                                            sessionStore.localized("schedule.semester_active"),
                                            tone: .success,
                                            compact: true
                                        )
                                    }
                                    if isSelected {
                                        VAUIcon("checkmark")
                                            .font(VAUType.footnoteMedium)
                                            .foregroundStyle(palette.accentBlue)
                                    }
                                }
                                .padding(VAUSpacing.md)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas)
            .navigationTitle(sessionStore.localized("schedule.semester_picker"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sessionStore.localized("common.done")) {
                        isSemesterSheetPresented = false
                    }
                }
            }
        }
    }

    private var remindersConfigSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.md) {
                        Toggle(
                            isOn: Binding(
                                get: { sessionStore.preferences.studyRemindersEnabled },
                                set: { enabled in
                                    Task {
                                        await sessionStore.setStudyReminders(enabled: enabled)
                                        await scheduleStore.syncReminders(
                                            enabled: enabled,
                                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                                            platformBridge: sessionStore.platformBridge
                                        )
                                    }
                                }
                            )
                        ) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sessionStore.localized("schedule.reminders_title"))
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)
                                Text(
                                    sessionStore.localized(
                                        "schedule.reminders_lead",
                                        arguments: ["minutes": "\(sessionStore.preferences.reminderLeadMinutes)"]
                                    )
                                )
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                            }
                        }
                        .tint(palette.accentBlue)

                        if sessionStore.preferences.studyRemindersEnabled {
                            ObsidianDivider()

                            HStack(spacing: VAUSpacing.xs) {
                                ForEach(LocalStudyReminder.supportedLeadMinutes, id: \.self) { minutes in
                                    let isSelected = sessionStore.preferences.reminderLeadMinutes == minutes
                                    Button {
                                        Task {
                                            await sessionStore.setStudyReminders(
                                                enabled: true,
                                                leadMinutes: minutes
                                            )
                                            await scheduleStore.syncReminders(
                                                enabled: true,
                                                leadMinutes: minutes,
                                                bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                                                platformBridge: sessionStore.platformBridge
                                            )
                                        }
                                    } label: {
                                        Text(
                                            sessionStore.localized(
                                                "schedule.duration_minutes",
                                                arguments: ["minutes": "\(minutes)"]
                                            )
                                        )
                                        .vauTextStyle(.metricCompact)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                        .foregroundStyle(isSelected ? palette.onAccent : palette.primaryInk)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            isSelected ? palette.accentBlue : palette.elevatedSurface,
                                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(.obsidianPressable)
                                }
                            }
                        }
                    }
                }

                Spacer()
            }
            .padding(VAUSpacing.md)
            .background(palette.canvas)
            .navigationTitle(sessionStore.localized("schedule.reminders_title"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sessionStore.localized("common.done")) {
                        isRemindersSheetPresented = false
                    }
                }
            }
        }
    }

    private var loadingPlaceholder: some View {
        VStack(spacing: VAUSpacing.sm) {
            ObsidianCard {
                VAUSkeletonBlock(height: 54)
            }
            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 90, height: 18, cornerRadius: VAURadius.pill)
                        VAUSkeletonBlock(height: 18)
                        VAUSkeletonBlock(width: 150, height: 14)
                    }
                }
            }
        }
    }

    private func loadInitial() async {
        async let lmsLoad: Void = refreshLMSFeed(force: false)
        await scheduleStore.loadInitial(
            repository: sessionStore.activeRepository,
            language: sessionStore.language,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
            platformBridge: sessionStore.platformBridge
        )
        await lmsLoad
    }

    private func reload(isRefresh: Bool) async {
        async let lmsLoad: Void = refreshLMSFeed(force: isRefresh)
        await scheduleStore.reloadSchedule(
            repository: sessionStore.activeRepository,
            language: sessionStore.language,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
            platformBridge: sessionStore.platformBridge,
            isRefresh: isRefresh
        )
        await lmsLoad
    }

    private func refreshLMSFeed(force: Bool) async {
        _ = await lmsFeed?.load(force: force)
    }
}

struct ScheduleToolbar: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    let language: AppLanguage
    let semester: String?
    let mode: ScheduleStore.ViewMode
    let reminders: Bool
    let leadMinutes: Int
    let showReminders: () -> Void
    let showFullSemester: () -> Void
    let showSemesters: () -> Void
    let changeMode: (ScheduleStore.ViewMode) -> Void

    private func text(_ key: String) -> String { L10n.string(key, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(text("tab.schedule"))
                    .vauTextStyle(.displayLarge)
                    .foregroundStyle(palette.primaryInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: showFullSemester) {
                    Label(
                        language == .vi ? "Toàn kỳ" : "Full Term",
                        systemImage: "calendar.badge.clock"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .background(palette.surface, in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(text("home.utility_semester_schedule"))
                Button(action: showReminders) {
                    VAUIcon(reminders ? "bell.fill" : "bell.slash")
                        .font(.system(size: 19))
                        .foregroundStyle(reminders ? palette.accentBlue : palette.secondaryInk)
                        .frame(width: 44, height: 44)
                        .background(palette.surface, in: Circle())
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(text("schedule.reminders_title"))
                .accessibilityValue(reminders
                    ? L10n.string("schedule.reminders_lead", language: language, arguments: ["minutes": "\(leadMinutes)"])
                    : text("common.no"))
            }
            let layout = type >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(action: showSemesters) {
                    HStack(spacing: 6) {
                        Text(semester ?? text("schedule.semester_picker"))
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                        VAUIcon("chevron.down").font(.caption)
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .buttonStyle(.obsidianPressable)
                HStack(spacing: 0) {
                    ForEach(ScheduleStore.ViewMode.allCases, id: \.self) { option in
                        let active = mode == option
                        Button {
                            if !active { changeMode(option) }
                        } label: {
                            Text(text(option == .week ? "schedule.week" : "schedule.month"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 65, minHeight: 36)
                                .background {
                                    if active {
                                        Capsule().fill(palette.primaryInk)
                                            .matchedGeometryEffect(id: "scope", in: selection)
                                    }
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 4)
                .background(palette.surface, in: Capsule())
                .animation(reduceMotion ? nil : VAUAnimation.snappy, value: mode)
            }
        }
    }
}
