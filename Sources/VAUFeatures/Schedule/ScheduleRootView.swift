import SwiftUI
import VAUCore
import VAUDesignSystem

public struct ScheduleRootView: View {
    @Environment(\.vauPalette) private var palette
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
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                modeAndSemesterControls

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
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.xs)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .navigationTitle(sessionStore.localized("schedule.title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    isRemindersSheetPresented = true
                } label: {
                    Image(
                        systemName: sessionStore.preferences.studyRemindersEnabled
                            ? "bell.badge"
                            : "bell.slash"
                    )
                    .foregroundStyle(
                        sessionStore.preferences.studyRemindersEnabled
                            ? palette.accentBlue
                            : palette.secondaryInk
                    )
                }
                .accessibilityLabel(sessionStore.localized("schedule.reminders_title"))
            }
        }
        .refreshable {
            await reload(isRefresh: true)
        }
        .task(id: reloadIdentity) {
            await loadInitial()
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
        "\(sessionStore.isDemoMode)-\(sessionStore.language.rawValue)-\(sessionStore.currentIdentity?.accountID ?? "")"
    }

    private var modeAndSemesterControls: some View {
        VStack(spacing: VAUSpacing.sm) {
            Picker(
                "",
                selection: Binding(
                    get: { scheduleStore.viewMode },
                    set: { newMode in
                        Task {
                            await scheduleStore.setViewMode(
                                newMode,
                                repository: sessionStore.activeRepository,
                                language: sessionStore.language,
                                bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                                remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                                leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                                platformBridge: sessionStore.platformBridge
                            )
                        }
                    }
                )
            ) {
                Text(sessionStore.localized("schedule.week"))
                    .tag(ScheduleStore.ViewMode.week)
                Text(sessionStore.localized("schedule.month"))
                    .tag(ScheduleStore.ViewMode.month)
            }
            .pickerStyle(.segmented)

            HStack(spacing: VAUSpacing.xs) {
                Button {
                    isSemesterSheetPresented = true
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "calendar.badge.clock")
                            .font(VAUType.footnoteMedium)
                            .foregroundStyle(palette.accentBlue)
                        Text(
                            scheduleStore.selectedSemester?.name
                                ?? sessionStore.localized("schedule.semester_picker")
                        )
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .allowsTightening(true)
                        Spacer(minLength: VAUSpacing.xxs)
                        Image(systemName: "chevron.down")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 9)
                    .background(
                        palette.surface,
                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    }
                }
                .buttonStyle(.obsidianPressable)

                Button {
                    isRemindersSheetPresented = true
                } label: {
                    StatusPill(
                        sessionStore.preferences.studyRemindersEnabled
                            ? "\(sessionStore.preferences.reminderLeadMinutes)m"
                            : sessionStore.localized("common.no"),
                        tone: sessionStore.preferences.studyRemindersEnabled ? .blue : .neutral,
                        systemImage: sessionStore.preferences.studyRemindersEnabled ? "bell.fill" : "bell.slash",
                        compact: false
                    )
                }
                .buttonStyle(.obsidianPressable)
            }
        }
    }

    @ViewBuilder
    private var scheduleContent: some View {
        switch scheduleStore.viewMode {
        case .week:
            WeekScheduleView(
                scheduleStore: scheduleStore,
                bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                language: sessionStore.language,
                onSelectDate: { date in
                    Task {
                        await scheduleStore.selectDate(
                            date,
                            repository: sessionStore.activeRepository,
                            language: sessionStore.language,
                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                            platformBridge: sessionStore.platformBridge
                        )
                    }
                },
                onShiftWeek: { delta in
                    Task {
                        await scheduleStore.shiftWeek(
                            by: delta,
                            repository: sessionStore.activeRepository,
                            language: sessionStore.language,
                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                            platformBridge: sessionStore.platformBridge
                        )
                    }
                },
                onJumpToToday: {
                    Task {
                        await scheduleStore.jumpToToday(
                            repository: sessionStore.activeRepository,
                            language: sessionStore.language,
                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                            platformBridge: sessionStore.platformBridge
                        )
                    }
                },
                onSelectEntry: { entry in
                    selectedEntry = entry
                },
                onOpenRoom: { room in
                    router.openCampusRoom(room)
                },
                onOpenLMS: { courseID in
                    router.openPortal(.lms(courseID: courseID))
                }
            )

        case .month:
            MonthScheduleView(
                scheduleStore: scheduleStore,
                bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                language: sessionStore.language,
                onSelectDate: { date in
                    Task {
                        await scheduleStore.selectDate(
                            date,
                            repository: sessionStore.activeRepository,
                            language: sessionStore.language,
                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                            platformBridge: sessionStore.platformBridge
                        )
                    }
                },
                onShiftMonth: { delta in
                    Task {
                        await scheduleStore.shiftMonth(
                            by: delta,
                            repository: sessionStore.activeRepository,
                            language: sessionStore.language,
                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                            platformBridge: sessionStore.platformBridge
                        )
                    }
                },
                onJumpToToday: {
                    Task {
                        await scheduleStore.jumpToToday(
                            repository: sessionStore.activeRepository,
                            language: sessionStore.language,
                            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
                            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
                            platformBridge: sessionStore.platformBridge
                        )
                    }
                },
                onSelectEntry: { entry in
                    selectedEntry = entry
                },
                onOpenRoom: { room in
                    router.openCampusRoom(room)
                },
                onOpenLMS: { courseID in
                    router.openPortal(.lms(courseID: courseID))
                }
            )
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
                                        Image(systemName: "checkmark")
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
                                        .foregroundStyle(isSelected ? Color.white : palette.primaryInk)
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
        await scheduleStore.loadInitial(
            repository: sessionStore.activeRepository,
            language: sessionStore.language,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
            platformBridge: sessionStore.platformBridge
        )
    }

    private func reload(isRefresh: Bool) async {
        await scheduleStore.reloadSchedule(
            repository: sessionStore.activeRepository,
            language: sessionStore.language,
            bellSchedule: sessionStore.preferences.fallbackBellSchedule,
            remindersEnabled: sessionStore.preferences.studyRemindersEnabled,
            leadMinutes: sessionStore.preferences.reminderLeadMinutes,
            platformBridge: sessionStore.platformBridge,
            isRefresh: isRefresh
        )
    }
}
