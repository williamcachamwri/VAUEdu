import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking
import VAUStorage

enum ExamPortalTab: String, CaseIterable, Hashable {
    case schedule
    case register
    case results

    func title(language: AppLanguage) -> String {
        switch self {
        case .schedule: language == .en ? "Schedule" : "Lịch thi"
        case .register: language == .en ? "Register" : "Đăng ký thi"
        case .results: language == .en ? "Scores" : "Điểm & PK"
        }
    }
}

enum ExamScheduleStatusFilter: String, CaseIterable, Hashable {
    case all
    case upcoming
    case completed

    func title(language: AppLanguage) -> String {
        switch self {
        case .all: language == .en ? "All" : "Tất cả"
        case .upcoming: language == .en ? "Upcoming" : "Sắp thi"
        case .completed: language == .en ? "Completed" : "Đã thi"
        }
    }
}

@Observable
final class ExamPortalStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum TimetableSync: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    private let endpoints: NativePortalEndpoints
    private let timetableEndpoints: CourseRegistrationEndpoints?
    private let preferencesStore: UserPreferencesStore?
    private let platformBridge: (any PlatformBridge)?
    private let accountKey: String?
    let bellSchedule: PeriodClockSchedule

    private(set) var timetableSync: TimetableSync = .idle
    private(set) var classBlocks: [SemesterScheduleBlock] = []

    private(set) var state: LoadState = .idle
    private(set) var overview = ExamPortalOverview()
    private(set) var isRefreshing = false

    var selectedTab: ExamPortalTab = .schedule
    var selectedYearID: String?
    var selectedSemesterID: String?
    var scheduleStatusFilter: ExamScheduleStatusFilter = .all
    var searchQuery: String = ""

    init(
        endpoints: NativePortalEndpoints,
        timetableEndpoints: CourseRegistrationEndpoints? = nil,
        bellSchedule: PeriodClockSchedule = .defaultVAU,
        initialTab: ExamPortalTab = .schedule,
        preferencesStore: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        accountKey: String? = nil
    ) {
        self.endpoints = endpoints
        self.timetableEndpoints = timetableEndpoints
        self.bellSchedule = bellSchedule
        self.selectedTab = initialTab
        self.preferencesStore = preferencesStore
        self.platformBridge = platformBridge
        self.accountKey = accountKey
    }

    var lessonBlockCount: Int {
        Set(classBlocks.filter(\.isClassSchedule).map(\.classGroupCode)).count
    }

    /// Loads the active semester timetable plus its neighbours once, so an exam window
    /// that straddles two semesters is still checked against the right lessons.
    func loadTimetableIfNeeded(force: Bool = false) async {
        guard let timetableEndpoints else {
            timetableSync = .failed
            return
        }
        if !force, timetableSync == .loaded || timetableSync == .loading { return }
        timetableSync = .loading

        guard let semesters = try? await timetableEndpoints.fetchAcademicSemesters(), !semesters.isEmpty else {
            timetableSync = .failed
            return
        }
        let activeIndex = semesters.firstIndex(where: \.isActive) ?? (semesters.count - 1)
        let wanted = [activeIndex - 1, activeIndex, activeIndex + 1]
            .filter { semesters.indices.contains($0) }
            .map { semesters[$0].id }

        var merged: [SemesterScheduleBlock] = []
        var anySucceeded = false
        await withTaskGroup(of: [SemesterScheduleBlock]?.self) { group in
            for id in wanted {
                group.addTask {
                    try? await timetableEndpoints.fetchSemesterSchedule(semesterId: id)
                }
            }
            for await blocks in group {
                guard let blocks else { continue }
                anySucceeded = true
                merged.append(contentsOf: blocks)
            }
        }
        classBlocks = merged
        timetableSync = anySucceeded ? .loaded : .failed
    }

    func busyBlocks(on isoDate: String, booking period: ExamAvailablePeriodItem) -> [ExamBusyBlock] {
        ExamSlotConflictChecker.busyBlocks(
            on: isoDate,
            classBlocks: classBlocks,
            registeredExams: overview.registrations,
            bells: bellSchedule,
            excludingExamPeriodID: period.examPeriodID,
            excludingCourseSectionID: period.courseSectionID
        )
    }

    func fit(of slot: ExamAvailableDateSlot, on isoDate: String, booking period: ExamAvailablePeriodItem) -> ExamSlotFit {
        ExamSlotConflictChecker.evaluate(
            slotStart: slot.startTime,
            slotEnd: slot.endTime,
            busy: busyBlocks(on: isoDate, booking: period),
            scheduleVerified: timetableSync == .loaded
        )
    }

    var openBookablePeriods: [ExamAvailablePeriodItem] {
        overview.availablePeriods.filter { period in
            period.canBookSlotNow && matchesSelectedTerm(yearID: period.academicYearID, semesterID: period.semesterID)
        }
    }

    var openRegistrationCount: Int {
        let fromPeriods = openBookablePeriods.count
        if fromPeriods > 0 { return fromPeriods }
        return filteredCourseGroups.filter(\.hasOpenRegistration).count
    }

    var availableSemesters: [ExamSemesterItem] {
        guard let selectedYearID else { return overview.semesters }
        return overview.semesters.filter { $0.academicYearID == selectedYearID }
    }

    func periods(for courseSectionID: String) -> [ExamAvailablePeriodItem] {
        overview.availablePeriods.filter { $0.courseSectionID == courseSectionID }
    }

    private func matchesSelectedTerm(yearID: String?, semesterID: String?) -> Bool {
        if let selectedYearID, let yearID, !yearID.isEmpty,
           yearID != "00000000-0000-0000-0000-000000000000", yearID != selectedYearID {
            return false
        }
        if let selectedSemesterID, let semesterID, !semesterID.isEmpty,
           semesterID != "00000000-0000-0000-0000-000000000000", semesterID != selectedSemesterID {
            return false
        }
        return true
    }

    var filteredRegistrations: [ExamRegistrationItem] {
        let statusFiltered = overview.registrations.filter { item in
            switch scheduleStatusFilter {
            case .all: true
            case .upcoming: !item.isCompletedSession
            case .completed: item.isCompletedSession
            }
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return statusFiltered }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return statusFiltered.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(item.courseSectionName) \(item.courseSectionCode) \(item.examPeriodName) \(item.roomName ?? "") \(item.computerName ?? "") \(item.semesterName ?? "")"
            ).lowercased()
            return hay.contains(needle)
        }
    }

    var filteredCourseGroups: [ExamCoursePeriodGroup] {
        let termFiltered = overview.courseGroups.filter {
            matchesSelectedTerm(yearID: $0.academicYearID, semesterID: $0.semesterID)
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return termFiltered }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return termFiltered.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(item.courseSectionName) \(item.subjectName) \(item.courseSectionCode) \(item.semesterName ?? "")"
            ).lowercased()
            return hay.contains(needle)
        }
    }

    var filteredResults: [ExamReviewableResultItem] {
        let termFiltered = overview.reviewableResults.filter {
            matchesSelectedTerm(yearID: $0.academicYearID, semesterID: $0.semesterID)
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return termFiltered }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return termFiltered.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(item.courseSectionName) \(item.courseSectionCode) \(item.examPeriodName) \(item.semesterName ?? "")"
            ).lowercased()
            return hay.contains(needle)
        }
    }

    func load(force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle {
            state = .loading
        } else {
            isRefreshing = true
        }
        defer { isRefreshing = false }

        do {
            overview = try await endpoints.fetchExamPortalOverview(
                academicYearID: selectedYearID,
                semesterID: selectedSemesterID
            )
            state = .loaded
            await syncExamNotifications(for: overview)
        } catch {
            if state != .loaded {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func syncExamNotifications(for data: ExamPortalOverview, now: Date = Date()) async {
        guard let platformBridge else { return }
        let snapshot = await preferencesStore?.loadSnapshot() ?? UserPreferencesSnapshot()
        let enabled = snapshot.studyRemindersEnabled || snapshot.lmsDeadlineRemindersEnabled
        let scheduled = data.buildUpcomingExamAndRegistrationReminders(
            enabled: enabled,
            leadMinutes: snapshot.reminderLeadMinutes,
            now: now
        )
        try? await platformBridge.syncExamPortalReminders(scheduled)

        if let preferencesStore, let accountKey, !accountKey.isEmpty {
            let previous = await preferencesStore.loadKnownExamOpenPeriodIDs(forAccount: accountKey)
            let (alerts, updated) = data.detectNewOpenExamRegistrationAlerts(
                previousKnownIDs: previous,
                enabled: enabled,
                now: now
            )
            await preferencesStore.saveKnownExamOpenPeriodIDs(updated, forAccount: accountKey)
            if !alerts.isEmpty {
                try? await platformBridge.postImmediateExamPortalNotifications(alerts)
            }
        }
    }

    func fetchPeriods(for courseSectionID: String) async throws -> [ExamAvailablePeriodItem] {
        try await endpoints.fetchExamPeriodsForCourse(courseSectionID: courseSectionID)
    }

    func fetchDates(
        courseSectionID: String,
        examPeriodID: String,
        examSkillCode: String?,
        fromDate: String?,
        toDate: String?
    ) async throws -> [ExamAvailableDateGroup] {
        try await endpoints.fetchExamDatesForSlotBooking(
            courseSectionID: courseSectionID,
            examPeriodID: examPeriodID,
            examSkillCode: examSkillCode,
            fromDate: fromDate,
            toDate: toDate
        )
    }

    func registerSlot(
        courseSectionID: String,
        examPeriodID: String,
        examSkillCode: String?,
        slotID: String,
        examDate: String,
        startTime: String,
        endTime: String
    ) async throws {
        try await endpoints.createExamRegistration(
            courseSectionID: courseSectionID,
            examPeriodID: examPeriodID,
            examSkillCode: examSkillCode,
            slotID: slotID,
            examDate: examDate,
            startTime: startTime,
            endTime: endTime
        )
        await load(force: true)
    }

    func submitReview(examReviewPeriodID: String, examResultID: String, reason: String) async throws {
        try await endpoints.submitExamReviewRequest(
            examReviewPeriodID: examReviewPeriodID,
            examResultID: examResultID,
            reason: reason
        )
        await load(force: true)
    }

    func cancelReview(id: String) async throws {
        try await endpoints.cancelExamReviewRequest(id: id)
        await load(force: true)
    }
}

public struct ExamPortalView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: ExamPortalStore
    private let environment: AppEnvironment
    private let platformBridge: any PlatformBridge
    private let language: AppLanguage
    private let router: AppRouter?
    private let onFocusRoom: ((String) -> Void)?

    @State private var hasAppeared = false
    @State private var selectedCourseGroup: ExamCoursePeriodGroup?
    @State private var directBookingPeriod: ExamAvailablePeriodItem?
    @State private var reviewTarget: ExamReviewableResultItem?
    @State private var pendingCancelReview: ExamReviewRequestItem?
    @State private var showsSEBInfoSheet = false
    @State private var toasts = ToastQueue()
    @State private var hapticTick = 0

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        language: AppLanguage = .vi,
        initialTab: ExamPortalInitialTab? = nil,
        router: AppRouter? = nil,
        preferencesStore: UserPreferencesStore? = nil,
        accountKey: String? = nil,
        bellSchedule: PeriodClockSchedule = .defaultVAU,
        onFocusRoom: ((String) -> Void)? = nil
    ) {
        let endpoints = NativePortalEndpoints(
            environment: environment,
            cookieProvider: { scope, force in
                try await platformBridge.acquirePortalCookieHeader(for: scope, forceRefresh: force)
            }
        )
        let startTab: ExamPortalTab = switch initialTab ?? router?.requestedExamPortalTab {
        case .register: .register
        case .results: .results
        case .schedule, .none: .schedule
        }
        self._store = State(
            initialValue: ExamPortalStore(
                endpoints: endpoints,
                timetableEndpoints: CourseRegistrationEndpoints(
                    environment: environment,
                    platformBridge: platformBridge
                ),
                bellSchedule: bellSchedule,
                initialTab: startTab,
                preferencesStore: preferencesStore,
                platformBridge: platformBridge,
                accountKey: accountKey
            )
        )
        self.environment = environment
        self.platformBridge = platformBridge
        self.language = language
        self.router = router
        self.onFocusRoom = onFocusRoom
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            VAURefreshScrollView(language: language, onRefresh: {
                await store.load(force: true)
            }) {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                    FlightHeading(
                        language == .en ? "Exam Portal" : "Cổng thi VAU",
                        route: .webPortal(.examPortal)
                    )

                    MetricStrip(
                        items: [
                            MetricTileItem(
                                id: "exam-sched",
                                label: language == .en ? "Exams" : "Lịch thi",
                                value: "\(store.overview.registrations.count)",
                                tone: .blue
                            ),
                            MetricTileItem(
                                id: "exam-open",
                                label: language == .en ? "Open Reg." : "Đang mở ĐK",
                                value: "\(store.openRegistrationCount)",
                                tone: .copper
                            ),
                            MetricTileItem(
                                id: "exam-scores",
                                label: language == .en ? "Scores" : "Điểm thi",
                                value: "\(store.overview.reviewableResults.count)",
                                tone: .success
                            ),
                            MetricTileItem(
                                id: "exam-reviews",
                                label: language == .en ? "Reviews" : "Phúc khảo",
                                value: "\(store.overview.reviewRequests.count)",
                                tone: .neutral
                            ),
                        ],
                        style: .dividedCard,
                        compact: true
                    )
                    .vauEntrance(visible: hasAppeared, index: 0)

                    FlightSelector(ExamPortalTab.allCases, value: $store.selectedTab) { tab in
                        tab.title(language: language)
                    }
                    .onChange(of: store.selectedTab) { _, _ in
                        hapticTick += 1
                    }
                    .vauEntrance(visible: hasAppeared, index: 1)

                    contentBody
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.canvas.ignoresSafeArea())
        }
        .toastStack(toasts)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    hapticTick += 1
                    showsSEBInfoSheet = true
                } label: {
                    Label(language == .en ? "Exam Guide" : "Hướng dẫn thi", systemImage: "book.pages")
                }
            }
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .task {
            if let requested = router?.requestedExamPortalTab {
                applyRequestedTab(requested)
                router?.requestedExamPortalTab = nil
            }
            await store.load()
            hasAppeared = true
        }
        .onChange(of: router?.requestedExamPortalTab) { _, next in
            guard let next else { return }
            applyRequestedTab(next)
            router?.requestedExamPortalTab = nil
        }
        .sheet(item: $selectedCourseGroup) { course in
            ExamCoursePeriodsSheet(
                course: course,
                store: store,
                language: language,
                onBooked: {
                    toasts.show(language == .en ? "Exam slot registered!" : "Đăng ký ca thi thành công!")
                }
            )
        }
        .sheet(item: $directBookingPeriod) { period in
            ExamSlotBookingSheet(
                period: period,
                store: store,
                language: language,
                onBooked: {
                    toasts.show(language == .en ? "Exam slot registered!" : "Đăng ký ca thi thành công!")
                }
            )
        }
        .sheet(item: $reviewTarget) { result in
            ExamReviewComposerSheet(
                result: result,
                store: store,
                language: language,
                onSubmitted: {
                    toasts.show(language == .en ? "Review request submitted" : "Đã gửi đơn phúc khảo thành công")
                }
            )
        }
        .sheet(isPresented: $showsSEBInfoSheet) {
            examGuideSheet
        }
        .confirmationDialog(
            language == .en ? "Cancel this review request?" : "Xác nhận hủy đơn phúc khảo?",
            isPresented: Binding(
                get: { pendingCancelReview != nil },
                set: { if !$0 { pendingCancelReview = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = pendingCancelReview {
                Button(language == .en ? "Cancel Request" : "Xác nhận hủy", role: .destructive) {
                    Task {
                        do {
                            try await store.cancelReview(id: target.id)
                            toasts.show(language == .en ? "Review request cancelled" : "Đã hủy đơn phúc khảo")
                        } catch {
                            toasts.show(error.localizedDescription, failure: true)
                        }
                        pendingCancelReview = nil
                    }
                }
            }
            Button(L10n.string("common.close", language: language), role: .cancel) {
                pendingCancelReview = nil
            }
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch store.state {
        case .idle, .loading:
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<4, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 170, height: 15)
                            VAUSkeletonBlock(height: 18)
                            VAUSkeletonBlock(width: 210, height: 14)
                        }
                    }
                }
            }
        case let .failed(msg):
            VAUErrorRetryView(
                title: language == .en ? "Cannot load Exam Portal" : "Chưa tải được dữ liệu Cổng thi",
                message: msg,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.load(force: true) }
            }
        case .loaded:
            if !store.overview.academicYears.isEmpty {
                filterDropdownRow
            }
            inlineSearchField

            switch store.selectedTab {
            case .schedule:
                scheduleTabContent
            case .register:
                registerTabContent
            case .results:
                resultsTabContent
            }
        }
    }

    private var inlineSearchField: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            VAUIcon("magnifyingglass")
                .font(VAUType.footnote)
                .foregroundStyle(palette.tertiaryInk)
            TextField(
                language == .en ? "Search subject, code, room..." : "Tìm môn thi, mã lớp, phòng, số máy...",
                text: $store.searchQuery
            )
            .vauTextStyle(.callout)
            .foregroundStyle(palette.primaryInk)
            .autocorrectionDisabled()
            if !store.searchQuery.isEmpty {
                Button {
                    store.searchQuery = ""
                } label: {
                    VAUIcon("xmark.circle.fill")
                        .font(VAUType.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, VAUSpacing.sm)
        .padding(.vertical, 10)
        .background(palette.elevatedSurface, in: shape)
        .overlay { shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
    }

    // MARK: - Tab 1: Exam Schedule

    @ViewBuilder
    private var scheduleTabContent: some View {
        HStack(spacing: VAUSpacing.xs) {
            ForEach(ExamScheduleStatusFilter.allCases, id: \.self) { filter in
                let active = store.scheduleStatusFilter == filter
                Button {
                    hapticTick += 1
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        store.scheduleStatusFilter = filter
                    }
                } label: {
                    Text(filter.title(language: language))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(active ? palette.onAccent : palette.secondaryInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            active ? palette.accentBlue : palette.elevatedSurface,
                            in: Capsule()
                        )
                }
                .buttonStyle(.obsidianPressable)
            }
            Spacer(minLength: 0)
        }

        let items = store.filteredRegistrations
        if items.isEmpty {
            VAUEmptyStateView(
                systemImage: "calendar.badge.clock",
                title: language == .en ? "No scheduled exams" : "Chưa có lịch thi",
                message: language == .en
                    ? "Your registered exam rooms and seats will appear here."
                    : "Các ca thi, phòng thi và số máy bạn đã đăng ký trong học kỳ đã chọn sẽ hiển thị tại đây."
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, exam in
                    examScheduleCard(exam)
                        .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                }
            }
        }
    }

    private var filterDropdownRow: some View {
        let selectedYearName = store.selectedYearID.flatMap { id in
            store.overview.academicYears.first(where: { $0.id == id })?.name
        }
        let selectedSemName = store.selectedSemesterID.flatMap { id in
            store.overview.semesters.first(where: { $0.id == id })?.name
        }

        return HStack(spacing: VAUSpacing.xs) {
            Menu {
                Button {
                    hapticTick += 1
                    store.selectedYearID = nil
                    store.selectedSemesterID = nil
                    Task { await store.load(force: true) }
                } label: {
                    if store.selectedYearID == nil {
                        Label(language == .en ? "All years" : "Tất cả năm học", systemImage: "checkmark")
                    } else {
                        Text(language == .en ? "All years" : "Tất cả năm học")
                    }
                }
                ForEach(store.overview.academicYears) { yr in
                    Button {
                        hapticTick += 1
                        store.selectedYearID = yr.id
                        store.selectedSemesterID = nil
                        Task { await store.load(force: true) }
                    } label: {
                        if store.selectedYearID == yr.id {
                            Label(yr.name, systemImage: "checkmark")
                        } else {
                            Text(yr.name)
                        }
                    }
                }
            } label: {
                dropdownCard(
                    eyebrow: language == .en ? "Year" : "Năm học",
                    value: selectedYearName ?? (language == .en ? "All" : "Tất cả"),
                    systemImage: "calendar",
                    active: store.selectedYearID != nil
                )
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    hapticTick += 1
                    store.selectedSemesterID = nil
                    Task { await store.load(force: true) }
                } label: {
                    if store.selectedSemesterID == nil {
                        Label(language == .en ? "All semesters" : "Tất cả học kỳ", systemImage: "checkmark")
                    } else {
                        Text(language == .en ? "All semesters" : "Tất cả học kỳ")
                    }
                }
                ForEach(store.availableSemesters) { sem in
                    let label = sem.academicYearName.map { "\(sem.name) (\($0))" } ?? sem.name
                    Button {
                        hapticTick += 1
                        store.selectedSemesterID = sem.id
                        Task { await store.load(force: true) }
                    } label: {
                        if store.selectedSemesterID == sem.id {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Text(label)
                        }
                    }
                }
            } label: {
                dropdownCard(
                    eyebrow: language == .en ? "Semester" : "Học kỳ",
                    value: selectedSemName ?? (language == .en ? "All" : "Tất cả"),
                    systemImage: "clock",
                    active: store.selectedSemesterID != nil
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func examScheduleCard(_ exam: ExamRegistrationItem) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(spacing: VAUSpacing.xs) {
                    if let sessionLabel = ExamPortalPresentation.sessionTypeLabel(
                        exam.examSessionType,
                        sitting: exam.sittingNumber,
                        language: language
                    ) {
                        StatusPill(
                            sessionLabel,
                            tone: exam.examSessionType?.uppercased() == "FINAL" ? .copper : .blue,
                            compact: true
                        )
                    } else if let format = exam.examFormatTitle ?? exam.examFormat, !format.isEmpty {
                        StatusPill(format, tone: .blue, compact: true, flexible: true)
                    }
                    StatusPill(
                        exam.isCompletedSession
                            ? (language == .en ? "Done" : "Đã thi")
                            : (exam.canExam
                                ? (language == .en ? "Eligible" : "Đủ ĐK")
                                : (language == .en ? "Ineligible" : "Chưa đủ ĐK")),
                        tone: exam.isCompletedSession ? .neutral : (exam.canExam ? .success : .danger),
                        compact: true
                    )
                    Spacer(minLength: 4)
                    if let mins = exam.examDurationMinutes, mins > 0 {
                        Text("\(mins)p")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                }

                Text(exam.courseSectionName)
                    .vauTextStyle(.bodyMedium)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    if !exam.courseSectionCode.isEmpty {
                        Text(exam.courseSectionCode)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentBlue)
                    }
                    Text("·")
                        .foregroundStyle(palette.tertiaryInk)
                    Text(exam.examPeriodName)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }

                if let date = exam.examDate, !date.isEmpty {
                    let timeRange = ExamPortalPresentation.timeRange(start: exam.examStartTime, end: exam.examEndTime)
                    let sessionPart = exam.examSessionName.map { " · \($0)" } ?? ""
                    Label(
                        "\(ExamPortalPresentation.formatDate(date))\(timeRange.isEmpty ? "" : " · \(timeRange)")\(sessionPart)",
                        systemImage: "calendar.badge.clock"
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                }

                if exam.roomName != nil || exam.computerName != nil || exam.examFormatTitle != nil {
                    ObsidianDivider()
                    HStack(spacing: VAUSpacing.sm) {
                        if let room = RoomCodeNormalizer.displayCode(for: exam.roomName), !room.isEmpty {
                            Button {
                                hapticTick += 1
                                onFocusRoom?(room)
                            } label: {
                                Label(room, systemImage: "mappin.and.ellipse")
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.accentBlue)
                            }
                            .buttonStyle(.plain)
                        }
                        if let pc = exam.computerName, !pc.isEmpty {
                            Label(
                                "\(language == .en ? "Seat" : "Máy") \(pc)",
                                systemImage: "desktopcomputer"
                            )
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentCopper)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.accentCopper.opacity(0.12), in: Capsule())
                        }
                        Spacer(minLength: 0)
                        if let format = exam.examFormatTitle, !format.isEmpty {
                            Text(format)
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                        }
                    }
                }

                if let note = exam.note ?? exam.documentNote, !note.isEmpty {
                    Text(note)
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !exam.canExam, let reason = exam.canExamReason, !reason.isEmpty {
                    Text(reason)
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Tab 2: Exam Registration

    @ViewBuilder
    private var registerTabContent: some View {
        let openPeriods = store.openBookablePeriods
        if !openPeriods.isEmpty {
            SectionHeader(
                language == .en ? "Open for Slot Booking" : "Đang mở chọn ca thi",
                subtitle: "\(openPeriods.count)"
            )
            VStack(spacing: VAUSpacing.sm) {
                ForEach(Array(openPeriods.enumerated()), id: \.element.id) { idx, period in
                    openPeriodRow(period)
                        .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                }
            }
        }

        let groups = store.filteredCourseGroups
        if groups.isEmpty && openPeriods.isEmpty {
            VAUEmptyStateView(
                systemImage: "list.bullet.clipboard",
                title: language == .en ? "No exam periods available" : "Chưa có đợt đăng ký thi",
                message: language == .en
                    ? "Your enrolled courses eligible for exam slot booking will appear here."
                    : "Các học phần thuộc học kỳ đã chọn có mở đăng ký ca thi sẽ xuất hiện tại đây."
            )
        } else if !groups.isEmpty {
            if !openPeriods.isEmpty {
                SectionHeader(
                    language == .en ? "Courses & Exam Periods" : "Theo lớp học phần",
                    subtitle: "\(groups.count)"
                )
            }
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { idx, course in
                    let coursePeriods = store.periods(for: course.courseSectionID)
                    let bookedCount = coursePeriods.filter(\.isRegistered).count
                    let openNow = course.hasOpenRegistration || coursePeriods.contains(where: \.canBookSlotNow)

                    Button {
                        hapticTick += 1
                        selectedCourseGroup = course
                    } label: {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            HStack(spacing: VAUSpacing.sm) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        StatusPill(
                                            openNow
                                                ? (language == .en ? "Open" : "Đang mở ĐK")
                                                : (bookedCount > 0
                                                    ? (language == .en ? "Registered \(bookedCount)/\(max(course.periodCount, bookedCount))" : "Đã ĐK \(bookedCount)/\(max(course.periodCount, bookedCount))")
                                                    : (language == .en ? "Closed" : "Đã đóng ĐK")),
                                            tone: openNow ? .success : (bookedCount > 0 ? .blue : .neutral),
                                            compact: true
                                        )
                                        if course.periodCount > 0 {
                                            Text("\(course.periodCount) \(language == .en ? "periods" : "đợt thi")")
                                                .vauTextStyle(.code)
                                                .foregroundStyle(palette.tertiaryInk)
                                        }
                                    }

                                    Text(course.courseSectionName)
                                        .vauTextStyle(.bodyMedium)
                                        .foregroundStyle(palette.primaryInk)
                                        .multilineTextAlignment(.leading)

                                    Text(
                                        [course.courseSectionCode, course.semesterName, course.academicYearName]
                                            .compactMap { $0 }
                                            .filter { !$0.isEmpty }
                                            .joined(separator: " · ")
                                    )
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                VAUIcon.disclosure
                            }
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                    .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                }
            }
        }
    }

    private func openPeriodRow(_ period: ExamAvailablePeriodItem) -> some View {
        let isVI = language != .en
        let parts = (period.startDate ?? "").prefix(10).split(separator: "-")
        let hasDate = parts.count == 3
        let weekday = period.startDate
            .flatMap { ExamSlotConflictChecker.vietnameseWeekday(isoDate: $0) }
            .map { CourseScheduleConflict.shortDayLabel($0, language: language) }
        let window: String? = {
            guard let s = period.startDate, let e = period.endDate else { return nil }
            let from = String(ExamPortalPresentation.formatDate(s).prefix(5))
            let to = String(ExamPortalPresentation.formatDate(e).prefix(5))
            return from == to ? from : "\(from) – \(to)"
        }()

        return Button {
            hapticTick += 1
            directBookingPeriod = period
        } label: {
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 1) {
                    if hasDate {
                        Text(isVI ? "TH\(parts[1])" : String(parts[1]))
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(palette.accentBlue)
                        Text(String(parts[2]))
                            .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(palette.primaryInk)
                        Text(weekday ?? "")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(palette.secondaryInk)
                    } else {
                        Image(systemName: "calendar")
                            .font(.title3)
                            .foregroundStyle(palette.accentBlue)
                    }
                }
                .frame(width: 52, height: 64)
                .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let label = ExamPortalPresentation.sessionTypeLabel(
                            period.sessionType,
                            sitting: period.sittingNumber,
                            language: language
                        ) {
                            Text(label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accentBlue)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if let end = period.registrationEndDate {
                            Text(ExamPortalPresentation.deadlineText(end, language: language))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.accentCopper)
                                .lineLimit(1)
                        }
                    }
                    Text(period.courseSectionName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Text(
                        [window.map { (isVI ? "Thi " : "Exams ") + $0 }, period.courseSectionCode]
                            .compactMap { $0 }
                            .joined(separator: " · ")
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                }

                VAUIcon.disclosure
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous))
        }
        .buttonStyle(.obsidianPressable(scale: 0.985))
        .accessibilityHint(isVI ? "Chọn ngày và ca thi" : "Pick a date and exam slot")
    }

    // MARK: - Tab 3: Scores & Exam Reviews

    @ViewBuilder
    private var resultsTabContent: some View {
        if !store.overview.reviewRequests.isEmpty {
            SectionHeader(
                language == .en ? "My Review Requests" : "Đơn phúc khảo đã gửi",
                subtitle: "\(store.overview.reviewRequests.count)"
            )
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(store.overview.reviewRequests) { req in
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(req.courseSectionName)
                                        .vauTextStyle(.bodyMedium)
                                        .foregroundStyle(palette.primaryInk)
                                    Text(req.courseSectionCode)
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                Spacer()
                                StatusPill(req.status, tone: .copper, compact: true)
                            }
                            if let reason = req.reason, !reason.isEmpty {
                                Text(reason)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                            if req.canCancel {
                                Button(role: .destructive) {
                                    pendingCancelReview = req
                                } label: {
                                    Label(language == .en ? "Cancel Request" : "Hủy đơn phúc khảo", systemImage: "xmark.circle")
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.danger)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }

        SectionHeader(
            language == .en ? "Published Exam Scores" : "Điểm thi đã công bố",
            subtitle: "\(store.filteredResults.count)"
        )

        let results = store.filteredResults
        if results.isEmpty {
            VAUEmptyStateView(
                systemImage: "doc.text.magnifyingglass",
                title: language == .en ? "No published exam scores" : "Chưa có điểm thi được công bố"
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(results.enumerated()), id: \.element.id) { idx, item in
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        HStack(alignment: .center, spacing: VAUSpacing.sm) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.courseSectionName)
                                    .vauTextStyle(.bodyMedium)
                                    .foregroundStyle(palette.primaryInk)
                                    .lineLimit(2)

                                Text(
                                    [
                                        ExamPortalPresentation.sessionTypeLabel(item.sessionType, sitting: nil, language: language),
                                        item.semesterName,
                                        item.examPeriodName,
                                        item.examSessionName,
                                    ]
                                        .compactMap { $0 }
                                        .filter { !$0.isEmpty }
                                        .joined(separator: " · ")
                                )
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)

                                HStack(spacing: VAUSpacing.xs) {
                                    if let date = item.examDate {
                                        Text(ExamPortalPresentation.formatDate(date))
                                            .vauTextStyle(.timestamp)
                                            .foregroundStyle(palette.tertiaryInk)
                                    }
                                    if let correct = item.correctAnswers, let total = item.totalQuestions, total > 0 {
                                        Text("· \(correct)/\(total) \(language == .en ? "correct" : "câu đúng")")
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.accentBlue)
                                    }
                                    if item.alreadyRequested {
                                        StatusPill(language == .en ? "Review requested" : "Đã gửi phúc khảo", tone: .copper, compact: true)
                                    } else if item.canSubmitReview {
                                        Button {
                                            hapticTick += 1
                                            reviewTarget = item
                                        } label: {
                                            Text(language == .en ? "Request Review" : "Đăng ký phúc khảo")
                                                .vauTextStyle(.footnoteMedium)
                                                .foregroundStyle(palette.accentBlue)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if let score = item.finalScore ?? item.originalScore {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(String(format: "%.1f", score))
                                        .vauTextStyle(.metric)
                                        .foregroundStyle(score >= 5.0 ? palette.success : palette.danger)
                                    if let letter = item.letterGrade, !letter.isEmpty {
                                        Text(letter)
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.secondaryInk)
                                    }
                                }
                            }
                        }
                    }
                    .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                }
            }
        }
    }

    private var examGuideSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            Label(
                                language == .en ? "Official Exam Environment" : "Quy định vào phòng thi trực tuyến",
                                systemImage: "lock.shield"
                            )
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.accentBlue)

                            Text(
                                language == .en
                                    ? "Online MCQ exams at VAU require Safe Exam Browser (SEB) on designated lab computers. Use this native portal to check your schedule, room, PC seat number, book slots, and review scores."
                                    : "Kỳ thi trắc nghiệm trực tuyến tại Học viện Hàng không Việt Nam bắt buộc sử dụng Safe Exam Browser (SEB) trên máy tính tại phòng thi. Bạn dùng Cổng thi native này để xem lịch thi, phòng thi, số máy, đăng ký ca thi và tra cứu điểm/phúc khảo."
                            )
                            .vauTextStyle(.callout)
                            .foregroundStyle(palette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Button {
                        let url = environment.examPortalBaseURL.appending(path: "user-guide")
                        Task { _ = await platformBridge.openExternalURL(url) }
                    } label: {
                        HStack {
                            Label(
                                language == .en ? "Open Official VAU Exam Guide" : "Mở tài liệu hướng dẫn thi chính thức",
                                systemImage: "doc.richtext"
                            )
                            .vauTextStyle(.headline)
                            Spacer()
                            VAUIcon("arrow.up.right.square")
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, 13)
                        .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Exam Guide" : "Hướng dẫn thi")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        showsSEBInfoSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func applyRequestedTab(_ tab: ExamPortalInitialTab) {
        switch tab {
        case .schedule: store.selectedTab = .schedule
        case .register: store.selectedTab = .register
        case .results: store.selectedTab = .results
        }
    }

    private func dropdownCard(
        eyebrow: String,
        value: String,
        systemImage: String,
        active: Bool
    ) -> some View {
        let accent = palette.accentBlue
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            VAUIcon(systemImage)
                .font(.body)
                .foregroundStyle(active ? accent : palette.secondaryInk)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(eyebrow)
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(active ? accent : palette.tertiaryInk)
                    .lineLimit(1)
                Text(value)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VAUIcon("chevron.up.chevron.down")
                .font(.system(size: 10))
                .foregroundStyle(active ? accent : palette.tertiaryInk)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(active ? accent.opacity(0.08) : palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(
                active ? accent.opacity(0.4) : palette.hairline,
                lineWidth: active ? 1 : VAURadius.hairline
            )
        }
    }
}

// MARK: - Course Exam Periods & Slot Booking Sheets

private struct ExamCoursePeriodsSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let course: ExamCoursePeriodGroup
    let store: ExamPortalStore
    let language: AppLanguage
    let onBooked: () -> Void

    @State private var periods: [ExamAvailablePeriodItem] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var bookingPeriod: ExamAvailablePeriodItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    if isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }.padding(.vertical, VAUSpacing.xl)
                    } else if let loadError {
                        VAUErrorRetryView(
                            title: L10n.string("common.error", language: language),
                            message: loadError,
                            retryTitle: L10n.string("common.retry", language: language)
                        ) {
                            Task { await reload() }
                        }
                    } else if periods.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "calendar",
                            title: language == .en ? "No periods found" : "Chưa có đợt thi cho môn này"
                        )
                    } else {
                        ForEach(periods) { period in
                            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        StatusPill(
                                            period.isRegistered && !period.canBookSlotNow
                                                ? (language == .en ? "Registered" : "Đã đăng ký")
                                                : (period.canBookSlotNow ? (language == .en ? "Open" : "Mở đăng ký") : (language == .en ? "Closed" : "Đã đóng")),
                                            tone: period.isRegistered && !period.canBookSlotNow ? .blue : (period.canBookSlotNow ? .success : .neutral),
                                            compact: true
                                        )
                                        if let sessionLabel = ExamPortalPresentation.sessionTypeLabel(
                                            period.sessionType,
                                            sitting: period.sittingNumber,
                                            language: language
                                        ) {
                                            StatusPill(sessionLabel, tone: .copper, compact: true)
                                        }
                                        StatusPill(
                                            period.canExam
                                                ? (language == .en ? "Eligible" : "Đủ ĐK thi")
                                                : (language == .en ? "Ineligible" : "Chưa đủ ĐK"),
                                            tone: period.canExam ? .success : .danger,
                                            compact: true
                                        )
                                    }

                                    Text(period.examPeriodName)
                                        .vauTextStyle(.headline)
                                        .foregroundStyle(palette.primaryInk)

                                    if let regStart = period.registrationStartDate, let regEnd = period.registrationEndDate {
                                        Text(
                                            "\(language == .en ? "Registration" : "Cổng ĐK"): \(ExamPortalPresentation.formatShortDateTime(regStart)) – \(ExamPortalPresentation.formatShortDateTime(regEnd))"
                                        )
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.secondaryInk)
                                    }

                                    if let s = period.startDate, let e = period.endDate {
                                        Text(
                                            "\(language == .en ? "Exam window" : "Lịch thi đợt"): \(ExamPortalPresentation.formatDate(s)) – \(ExamPortalPresentation.formatDate(e))"
                                        )
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                    }

                                    if period.isRegistered && !period.canBookSlotNow {
                                        VStack(alignment: .leading, spacing: 3) {
                                            if let d = period.bookedDate {
                                                let tr = ExamPortalPresentation.timeRange(start: period.bookedStartTime, end: period.bookedEndTime)
                                                Label("\(ExamPortalPresentation.formatDate(d)) \(tr)", systemImage: "calendar.badge.clock")
                                                    .vauTextStyle(.footnoteMedium)
                                                    .foregroundStyle(palette.primaryInk)
                                            }
                                            if let room = period.bookedRoomName, !room.isEmpty {
                                                Label(
                                                    [room, period.bookedComputerName.flatMap { $0.isEmpty ? nil : "Máy \($0)" }].compactMap { $0 }.joined(separator: " · "),
                                                    systemImage: "desktopcomputer"
                                                )
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.accentBlue)
                                            }
                                            if let note = period.bookedNote ?? period.canRegisterReason, !note.isEmpty {
                                                Text(note)
                                                    .vauTextStyle(.timestamp)
                                                    .foregroundStyle(palette.secondaryInk)
                                            }
                                        }
                                    } else if period.canBookSlotNow {
                                        Button {
                                            bookingPeriod = period
                                        } label: {
                                            HStack {
                                                VAUIcon("calendar.badge.plus")
                                                Text(language == .en ? "Choose Exam Time Slot" : "Chọn ngày & khung giờ thi")
                                                    .vauTextStyle(.footnoteMedium)
                                            }
                                            .foregroundStyle(palette.onAccent)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                            .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                                        }
                                        .buttonStyle(.obsidianPressable)
                                        .padding(.top, 4)
                                    } else if let reason = period.canRegisterReason ?? period.canExamReason, !reason.isEmpty {
                                        Text(reason)
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.secondaryInk)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(course.courseSectionName)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                }
            }
            .task { await reload() }
            .sheet(item: $bookingPeriod) { period in
                ExamSlotBookingSheet(
                    period: period,
                    store: store,
                    language: language,
                    onBooked: {
                        onBooked()
                        Task { await reload() }
                    }
                )
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func reload() async {
        isLoading = true
        loadError = nil
        do {
            periods = try await store.fetchPeriods(for: course.courseSectionID)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}

private struct ExamSlotBookingSheet: View {
    private enum SlotFilter: String, CaseIterable, Hashable {
        case fits
        case open
        case all

        func title(isVI: Bool) -> String {
            switch self {
            case .fits: isVI ? "Hợp lịch" : "Fits"
            case .open: isVI ? "Còn chỗ" : "Open"
            case .all: isVI ? "Tất cả" : "All"
            }
        }
    }

    private enum DayHealth {
        case fits
        case clashesOnly
        case full
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var railSelection
    @Namespace private var filterSelection

    let period: ExamAvailablePeriodItem
    let store: ExamPortalStore
    let language: AppLanguage
    let onBooked: () -> Void

    @State private var dateGroups: [ExamAvailableDateGroup] = []
    @State private var selectedDate: String?
    @State private var filter: SlotFilter = .open
    @State private var selectedSlot: ExamAvailableDateSlot?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var bookingError: String?
    @State private var showsConfirm = false
    @State private var isBooking = false
    @State private var hapticTick = 0

    private var isVI: Bool { language != .en }

    // MARK: Derived state

    private var selectedGroup: ExamAvailableDateGroup? {
        dateGroups.first { $0.examDate == selectedDate } ?? dateGroups.first
    }

    private func fit(_ slot: ExamAvailableDateSlot, on date: String) -> ExamSlotFit {
        store.fit(of: slot, on: date, booking: period)
    }

    private func isOpen(_ slot: ExamAvailableDateSlot) -> Bool {
        slot.remainingCapacity > 0
    }

    private func slots(in group: ExamAvailableDateGroup, for filter: SlotFilter) -> [ExamAvailableDateSlot] {
        let sorted = group.timeSlots.sorted {
            (ExamSlotConflictChecker.minutes(fromClock: $0.startTime) ?? 0)
                < (ExamSlotConflictChecker.minutes(fromClock: $1.startTime) ?? 0)
        }
        switch filter {
        case .all:
            return sorted
        case .open:
            return sorted.filter(isOpen)
        case .fits:
            return sorted.filter { isOpen($0) && !fit($0, on: group.examDate).isConflict }
        }
    }

    private func health(of group: ExamAvailableDateGroup) -> DayHealth {
        let open = group.timeSlots.filter(isOpen)
        if open.isEmpty { return .full }
        return open.contains { !fit($0, on: group.examDate).isConflict } ? .fits : .clashesOnly
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header

                    if isLoading {
                        loadingSkeleton
                    } else if let loadError {
                        VAUErrorRetryView(
                            title: L10n.string("common.error", language: language),
                            message: loadError,
                            retryTitle: L10n.string("common.retry", language: language)
                        ) {
                            Task { await loadSlots() }
                        }
                    } else if dateGroups.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "calendar.badge.exclamationmark",
                            title: isVI ? "Đợt này chưa mở khung giờ nào" : "No exam slots published yet",
                            message: isVI
                                ? "Phòng khảo thí chưa công bố ca thi cho học phần này. Kéo xuống để tải lại sau."
                                : "The exam office hasn't published slots for this course yet."
                        )
                    } else {
                        dateRail
                        if let group = selectedGroup {
                            dayPanel(group)
                            filterBar(group)
                            slotList(group)
                        }
                    }
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(palette.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let slot = selectedSlot, let group = selectedGroup {
                    confirmBar(slot: slot, date: group.examDate)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : VAUAnimation.snappy, value: selectedSlot?.id)
            .animation(reduceMotion ? nil : VAUAnimation.snappy, value: selectedDate)
            .animation(reduceMotion ? nil : VAUAnimation.snappy, value: filter)
            .navigationTitle(isVI ? "Chọn ca thi" : "Pick Exam Slot")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) { dismiss() }
                }
            }
            .vauSensoryFeedback(trigger: hapticTick, style: .selection)
            .task {
                async let slots: Void = loadSlots()
                async let timetable: Void = store.loadTimetableIfNeeded()
                _ = await (slots, timetable)
                pickInitialDateIfNeeded()
            }
            .onChange(of: selectedDate) { _, _ in
                selectedSlot = nil
                bookingError = nil
            }
            .confirmationDialog(
                isVI ? "Đăng ký ca thi này?" : "Register this exam slot?",
                isPresented: $showsConfirm,
                titleVisibility: .visible
            ) {
                if let slot = selectedSlot, let group = selectedGroup {
                    Button(isVI ? "Đăng ký" : "Register") {
                        Task { await book(date: group.examDate, slot: slot) }
                    }
                }
                Button(L10n.string("common.cancel", language: language), role: .cancel) {}
            } message: {
                if let slot = selectedSlot, let group = selectedGroup {
                    Text(confirmMessage(slot: slot, date: group.examDate))
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let label = ExamPortalPresentation.sessionTypeLabel(
                    period.sessionType,
                    sitting: period.sittingNumber,
                    language: language
                ) {
                    Text(label.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(palette.accentBlue)
                }
                Spacer(minLength: 4)
                if let end = period.registrationEndDate {
                    Text(ExamPortalPresentation.deadlineText(end, language: language))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.accentCopper)
                }
            }

            Text(period.courseSectionName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.primaryInk)
                .fixedSize(horizontal: false, vertical: true)

            Text("\(period.courseSectionCode) · \(period.examPeriodName)")
                .font(.footnote.monospaced())
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)

            timetableStatus
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var timetableStatus: some View {
        switch store.timetableSync {
        case .idle, .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(isVI ? "Đang đối chiếu với lịch học…" : "Checking against your timetable…")
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryInk)
        case .loaded:
            HStack(spacing: 6) {
                Circle().fill(palette.success).frame(width: 6, height: 6)
                Text(
                    isVI
                        ? "Đã đối chiếu \(store.lessonBlockCount) lớp học phần và \(store.overview.registrations.count) ca thi đã đăng ký"
                        : "Checked against \(store.lessonBlockCount) classes and \(store.overview.registrations.count) booked exams"
                )
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryInk)
        case .failed:
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(palette.warning)
                Text(isVI ? "Chưa đối chiếu được lịch học" : "Timetable check unavailable")
                    .foregroundStyle(palette.secondaryInk)
                Button(isVI ? "Thử lại" : "Retry") {
                    Task { await store.loadTimetableIfNeeded(force: true) }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accentBlue)
            }
            .font(.caption)
        }
    }

    // MARK: Date rail

    private var dateRail: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(dateGroups) { group in
                        dayCell(group).id(group.examDate)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
            .onAppear {
                if let selectedDate { proxy.scrollTo(selectedDate, anchor: .center) }
            }
        }
    }

    private func dayCell(_ group: ExamAvailableDateGroup) -> some View {
        let active = group.examDate == selectedGroup?.examDate
        let parts = group.examDate.prefix(10).split(separator: "-")
        let day = parts.count == 3 ? String(parts[2]) : "—"
        let month = parts.count == 3 ? String(parts[1]) : ""
        let weekday = ExamSlotConflictChecker.vietnameseWeekday(isoDate: group.examDate)
            .map { CourseScheduleConflict.shortDayLabel($0, language: language) } ?? ""
        let state = health(of: group)
        let dot: Color = switch state {
        case .fits: palette.success
        case .clashesOnly: palette.danger
        case .full: palette.tertiaryInk.opacity(0.5)
        }
        let ink = active ? palette.canvas : palette.primaryInk
        let subInk = active ? palette.canvas.opacity(0.7) : palette.secondaryInk

        return Button {
            hapticTick += 1
            selectedDate = group.examDate
        } label: {
            VStack(spacing: 3) {
                Text(weekday)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(subInk)
                Text(day)
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(state == .full && !active ? palette.tertiaryInk : ink)
                Text(isVI ? "Th\(month)" : month)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(subInk)
                Capsule()
                    .fill(dot)
                    .frame(width: 14, height: 3)
                    .padding(.top, 2)
            }
            .frame(width: 54, height: 86)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.primaryInk)
                        .matchedGeometryEffect(id: "exam-day", in: railSelection)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.surface)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.obsidianPressable(scale: 0.96))
        .accessibilityLabel("\(weekday) \(ExamPortalPresentation.formatDate(group.examDate))")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: Day panel — the student's own commitments on that date

    private func dayPanel(_ group: ExamAvailableDateGroup) -> some View {
        let busy = store.busyBlocks(on: group.examDate, booking: period)
        let weekday = ExamSlotConflictChecker.vietnameseWeekday(isoDate: group.examDate)
            .map { CourseScheduleConflict.dayLabel($0, language: language) } ?? ""
        let visible = slots(in: group, for: filter)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(weekday), \(ExamPortalPresentation.formatDate(group.examDate))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                Spacer(minLength: 6)
                Text(
                    busy.isEmpty
                        ? (isVI ? "Ngày trống" : "Free day")
                        : (isVI ? "\(busy.count) lịch bận" : "\(busy.count) busy")
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(busy.isEmpty ? palette.success : palette.secondaryInk)
            }

            ExamDayRibbon(
                busy: busy,
                slots: visible.map { slot in
                    ExamDayRibbon.Mark(
                        id: slot.id,
                        start: ExamSlotConflictChecker.minutes(fromClock: slot.startTime) ?? 0,
                        end: ExamSlotConflictChecker.minutes(fromClock: slot.endTime) ?? 0,
                        clashes: fit(slot, on: group.examDate).isConflict
                    )
                },
                selectedID: selectedSlot?.id
            )

            if busy.isEmpty {
                Text(
                    store.timetableSync == .loaded
                        ? (isVI ? "Bạn không có buổi học hay ca thi nào khác trong ngày này." : "No classes or other exams this day.")
                        : (isVI ? "Chưa có dữ liệu lịch học để đối chiếu." : "No timetable data to compare yet.")
                )
                .font(.footnote)
                .foregroundStyle(palette.secondaryInk)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(busy) { block in
                        busyRow(block)
                    }
                }
            }
        }
        .padding(14)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func busyRow(_ block: ExamBusyBlock) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(block.kind == .exam ? palette.accentCopper : palette.secondaryInk.opacity(0.55))
                .frame(width: 3, height: 30)
            Text(block.timeText)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.primaryInk)
                .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(.footnote)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                Text(
                    [
                        block.kind == .exam ? (isVI ? "Ca thi đã đăng ký" : "Booked exam") : block.periodLabel,
                        block.room,
                    ]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                )
                .font(.caption2)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Filter

    private func filterBar(_ group: ExamAvailableDateGroup) -> some View {
        HStack(spacing: 2) {
            ForEach(SlotFilter.allCases, id: \.self) { option in
                let active = filter == option
                let count = slots(in: group, for: option).count
                Button {
                    hapticTick += 1
                    filter = option
                } label: {
                    HStack(spacing: 5) {
                        Text(option.title(isVI: isVI))
                        Text("\(count)")
                            .monospacedDigit()
                            .foregroundStyle(active ? palette.canvas.opacity(0.7) : palette.tertiaryInk)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background {
                        if active {
                            Capsule()
                                .fill(palette.primaryInk)
                                .matchedGeometryEffect(id: "exam-filter", in: filterSelection)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(palette.surface, in: Capsule())
    }

    // MARK: Slots

    @ViewBuilder
    private func slotList(_ group: ExamAvailableDateGroup) -> some View {
        let visible = slots(in: group, for: filter)
        if visible.isEmpty {
            VStack(spacing: 6) {
                Text(
                    filter == .fits
                        ? (isVI ? "Mọi ca còn chỗ đều trùng lịch của bạn" : "Every open slot clashes with your schedule")
                        : (isVI ? "Ngày này đã hết chỗ" : "This day is fully booked")
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryInk)
                Text(
                    filter == .fits
                        ? (isVI ? "Thử ngày khác có vạch xanh, hoặc chọn \"Còn chỗ\" để xem cả ca trùng." : "Try a day with a green mark, or switch to Open.")
                        : (isVI ? "Chọn ngày khác trên thanh lịch phía trên." : "Pick another day above.")
                )
                .font(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        } else {
            VStack(spacing: 10) {
                ForEach(visible) { slot in
                    slotRow(slot, date: group.examDate)
                }
            }
        }
    }

    private func slotRow(_ slot: ExamAvailableDateSlot, date: String) -> some View {
        let full = !isOpen(slot)
        let slotFit = fit(slot, on: date)
        let chosen = selectedSlot?.id == slot.id
        let startText = String(slot.startTime.prefix(5))
        let endText = String(slot.endTime.prefix(5))
        let duration: Int? = {
            guard let s = ExamSlotConflictChecker.minutes(fromClock: slot.startTime),
                  let e = ExamSlotConflictChecker.minutes(fromClock: slot.endTime), e > s
            else { return nil }
            return e - s
        }()
        let ring: Color = slotFit.isConflict ? palette.danger : palette.accentBlue

        return Button {
            hapticTick += 1
            bookingError = nil
            selectedSlot = chosen ? nil : slot
        } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(startText)
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(palette.primaryInk)
                    Text(endText)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                    if let duration {
                        Text(isVI ? "\(duration) phút" : "\(duration) min")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.tertiaryInk)
                            .padding(.top, 2)
                    }
                }
                .frame(width: 66, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if let room = slot.roomName, !room.isEmpty {
                            Label(RoomCodeNormalizer.displayCode(for: room) ?? room, systemImage: "mappin.and.ellipse")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(capacityText(slot))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(full ? palette.danger : palette.secondaryInk)
                    }
                    capacityBar(slot)
                    fitLine(slotFit)
                    if let note = slot.note, !note.isEmpty {
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(palette.tertiaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen ? ring : palette.hairline)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(chosen ? ring : .clear, lineWidth: 1.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.obsidianPressable(scale: 0.985))
        .disabled(full || isBooking)
        .opacity(full ? 0.5 : 1)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func capacityText(_ slot: ExamAvailableDateSlot) -> String {
        if slot.remainingCapacity <= 0 { return isVI ? "Hết chỗ" : "Full" }
        if let total = slot.totalCapacity, total > 0 {
            return isVI ? "Còn \(slot.remainingCapacity)/\(total)" : "\(slot.remainingCapacity)/\(total) left"
        }
        return isVI ? "Còn \(slot.remainingCapacity)" : "\(slot.remainingCapacity) left"
    }

    private func capacityBar(_ slot: ExamAvailableDateSlot) -> some View {
        let total = max(slot.totalCapacity ?? 0, slot.remainingCapacity, 1)
        let used = Double(total - max(0, slot.remainingCapacity)) / Double(total)
        let remainingShare = 1 - used
        let tint: Color = slot.remainingCapacity <= 0
            ? palette.danger
            : (remainingShare < 0.2 ? palette.warning : palette.success)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.elevatedSurface)
                Capsule()
                    .fill(tint.opacity(0.85))
                    .frame(width: max(4, geo.size.width * used))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func fitLine(_ slotFit: ExamSlotFit) -> some View {
        switch slotFit {
        case .free:
            Label(isVI ? "Không trùng lịch học" : "No clash with classes", systemImage: "checkmark.circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.success)
        case let .tight(block, gap):
            Label(
                isVI
                    ? "Sát giờ \(block.title) · cách \(gap) phút"
                    : "Tight: \(gap) min from \(block.title)",
                systemImage: "clock.badge.exclamationmark"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.warning)
            .lineLimit(2)
        case let .conflict(blocks):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(blocks.prefix(2)) { block in
                    Label(
                        isVI
                            ? "Trùng \(block.title) · \(block.periodLabel ?? block.timeText)"
                            : "Clashes with \(block.title) · \(block.periodLabel ?? block.timeText)",
                        systemImage: block.kind == .exam ? "doc.text" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.danger)
                    .lineLimit(2)
                }
                if blocks.count > 2 {
                    Text(isVI ? "+\(blocks.count - 2) lịch khác" : "+\(blocks.count - 2) more")
                        .font(.caption2)
                        .foregroundStyle(palette.danger.opacity(0.8))
                }
            }
        case .unknown:
            Label(isVI ? "Chưa đối chiếu lịch học" : "Timetable not checked", systemImage: "questionmark.circle")
                .font(.caption)
                .foregroundStyle(palette.tertiaryInk)
        }
    }

    // MARK: Confirm bar

    private func confirmBar(slot: ExamAvailableDateSlot, date: String) -> some View {
        let slotFit = fit(slot, on: date)
        let clashes = slotFit.isConflict
        let weekday = ExamSlotConflictChecker.vietnameseWeekday(isoDate: date)
            .map { CourseScheduleConflict.shortDayLabel($0, language: language) } ?? ""
        let room = slot.roomName.flatMap { RoomCodeNormalizer.displayCode(for: $0) ?? $0 }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(weekday) \(ExamPortalPresentation.formatDate(date).prefix(5)) · \(ExamPortalPresentation.timeRange(start: slot.startTime, end: slot.endTime))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.primaryInk)
                    if let room, !room.isEmpty {
                        Text(room)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryInk)
                    }
                }
                Spacer(minLength: 6)
                Button {
                    selectedSlot = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.secondaryInk)
                        .frame(width: 30, height: 30)
                        .background(palette.surface, in: Circle())
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(isVI ? "Bỏ chọn" : "Deselect")
            }

            if case let .conflict(blocks) = slotFit, let first = blocks.first {
                Text(
                    isVI
                        ? "Ca này trùng \(first.title) (\(first.timeText)). Bạn sẽ phải xin vắng buổi đó."
                        : "This overlaps \(first.title) (\(first.timeText))."
                )
                .font(.caption)
                .foregroundStyle(palette.danger)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let bookingError {
                Text(bookingError)
                    .font(.caption)
                    .foregroundStyle(palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                hapticTick += 1
                showsConfirm = true
            } label: {
                HStack(spacing: 8) {
                    if isBooking {
                        ProgressView().tint(palette.onAccent)
                    }
                    Text(
                        clashes
                            ? (isVI ? "Vẫn đăng ký ca này" : "Register anyway")
                            : (isVI ? "Đăng ký ca này" : "Register this slot")
                    )
                    .font(.body.weight(.semibold))
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(
                    clashes ? palette.danger : palette.accentBlue,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(.obsidianPressable)
            .disabled(isBooking)
        }
        .padding(16)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(palette.isDark ? 0.4 : 0.12), radius: 18, y: 6)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func confirmMessage(slot: ExamAvailableDateSlot, date: String) -> String {
        let when = "\(ExamPortalPresentation.formatDate(date)) · \(ExamPortalPresentation.timeRange(start: slot.startTime, end: slot.endTime))"
        var lines = ["\(period.courseSectionName)", when]
        if case let .conflict(blocks) = fit(slot, on: date), let first = blocks.first {
            lines.append(isVI ? "Trùng: \(first.title) \(first.timeText)" : "Clashes: \(first.title) \(first.timeText)")
        }
        lines.append(isVI ? "Ca thi đã đăng ký không thể tự hủy." : "Booked exam slots cannot be cancelled.")
        return lines.joined(separator: "\n")
    }

    // MARK: Loading

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.surface)
                        .frame(width: 54, height: 86)
                }
            }
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.surface)
                    .frame(height: 96)
            }
        }
        .redacted(reason: .placeholder)
    }

    private func pickInitialDateIfNeeded() {
        guard selectedDate == nil, !dateGroups.isEmpty else { return }
        selectedDate = dateGroups.first { health(of: $0) == .fits }?.examDate
            ?? dateGroups.first { health(of: $0) == .clashesOnly }?.examDate
            ?? dateGroups.first?.examDate
        if let group = selectedGroup, health(of: group) == .fits {
            filter = .open
        }
    }

    private func loadSlots() async {
        isLoading = true
        loadError = nil
        do {
            dateGroups = try await store.fetchDates(
                courseSectionID: period.courseSectionID,
                examPeriodID: period.examPeriodID,
                examSkillCode: period.examSkillCode,
                fromDate: period.startDate,
                toDate: period.endDate
            )
            .sorted { $0.examDate < $1.examDate }
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func book(date: String, slot: ExamAvailableDateSlot) async {
        isBooking = true
        bookingError = nil
        defer { isBooking = false }
        do {
            try await store.registerSlot(
                courseSectionID: period.courseSectionID,
                examPeriodID: period.examPeriodID,
                examSkillCode: period.examSkillCode,
                slotID: slot.examRegistrationSlotID,
                examDate: date,
                startTime: slot.startTime,
                endTime: slot.endTime
            )
            onBooked()
            dismiss()
        } catch {
            bookingError = error.localizedDescription
        }
    }
}

/// A 06:30–21:30 strip of the chosen day: grey for lessons and booked exams,
/// outlines for open exam slots, filled for the one the student picked.
private struct ExamDayRibbon: View {
    struct Mark: Identifiable, Hashable {
        let id: String
        let start: Int
        let end: Int
        let clashes: Bool
    }

    @Environment(\.vauPalette) private var palette

    let busy: [ExamBusyBlock]
    let slots: [Mark]
    let selectedID: String?

    private var range: ClosedRange<Int> {
        let earliest = min(390, (busy.map(\.startMinutes) + slots.map(\.start)).min() ?? 390)
        let latest = max(1290, (busy.map(\.endMinutes) + slots.map(\.end)).max() ?? 1290)
        return earliest...latest
    }

    var body: some View {
        let span = CGFloat(range.upperBound - range.lowerBound)
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                let x: (Int) -> CGFloat = { CGFloat($0 - range.lowerBound) / span * w }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.elevatedSurface)

                    ForEach(busy) { block in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(block.kind == .exam ? palette.accentCopper.opacity(0.45) : palette.secondaryInk.opacity(0.35))
                            .frame(width: max(3, x(block.endMinutes) - x(block.startMinutes)), height: 14)
                            .offset(x: x(block.startMinutes))
                    }

                    ForEach(slots) { mark in
                        let chosen = mark.id == selectedID
                        let tint = mark.clashes ? palette.danger : palette.accentBlue
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(chosen ? tint : tint.opacity(0.12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(tint.opacity(chosen ? 0 : 0.6), lineWidth: 1)
                            )
                            .frame(width: max(4, x(mark.end) - x(mark.start)), height: chosen ? 22 : 18)
                            .offset(x: x(mark.start))
                    }
                }
                .frame(height: 24)
            }
            .frame(height: 24)

            GeometryReader { geo in
                let w = geo.size.width
                ForEach(Array(stride(from: 7, through: 21, by: 2)), id: \.self) { hour in
                    let pos = CGFloat(hour * 60 - range.lowerBound) / span * w
                    Text("\(hour)h")
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.tertiaryInk)
                        .fixedSize()
                        .position(x: pos, y: 6)
                }
            }
            .frame(height: 12)
        }
        .accessibilityHidden(true)
    }
}

private struct ExamReviewComposerSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let result: ExamReviewableResultItem
    let store: ExamPortalStore
    let language: AppLanguage
    let onSubmitted: () -> Void

    @State private var reason = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.courseSectionName)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                            Text("\(result.courseSectionCode) · \(result.examPeriodName)")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                            if let score = result.finalScore ?? result.originalScore {
                                Text("\(language == .en ? "Score" : "Điểm hiện tại"): \(String(format: "%.1f", score))")
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.accentBlue)
                            }
                        }
                    }

                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            Text(language == .en ? "Reason for Review" : "Lý do xin phúc khảo")
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                            TextEditor(text: $reason)
                                .frame(minHeight: 110)
                                .scrollContentBackground(.hidden)
                                .padding(VAUSpacing.xs)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                                .foregroundStyle(palette.primaryInk)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.danger)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            if isSubmitting { ProgressView().tint(palette.onAccent).controlSize(.small) }
                            Text(language == .en ? "Submit Review Request" : "Gửi đơn phúc khảo")
                                .vauTextStyle(.headline)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(isSubmitting)
                }
                .padding(VAUSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Exam Review" : "Đăng ký phúc khảo")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submit() async {
        guard let periodID = result.examReviewPeriodID, !periodID.isEmpty else { return }
        let clean = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 5 else {
            errorMessage = language == .en ? "Please enter a brief reason." : "Vui lòng nhập lý do phúc khảo."
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await store.submitReview(examReviewPeriodID: periodID, examResultID: result.examResultID, reason: clean)
            onSubmitted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private enum ExamPortalPresentation {
    static func formatDate(_ raw: String) -> String {
        let prefix = String(raw.prefix(10))
        let parts = prefix.split(separator: "-")
        if parts.count == 3 {
            return "\(parts[2])/\(parts[1])/\(parts[0])"
        }
        return prefix
    }

    static func formatShortDateTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "dd/MM HH:mm"
        return df.string(from: date)
    }

    static func sessionTypeLabel(_ raw: String?, sitting: Int?, language: AppLanguage) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let base: String = switch raw.uppercased() {
        case "MIDTERM": language == .en ? "Midterm" : "Giữa kỳ"
        case "FINAL": language == .en ? "Final" : "Cuối kỳ"
        case "MAKEUP", "RETAKE": language == .en ? "Retake" : "Thi lại"
        default: raw
        }
        if let sitting, sitting > 0 {
            return "\(base) · \(language == .en ? "Try" : "Lần") \(sitting)"
        }
        return base
    }

    static func deadlineText(_ end: Date, language: AppLanguage, now: Date = Date()) -> String {
        let isVI = language != .en
        let seconds = end.timeIntervalSince(now)
        if seconds <= 0 { return isVI ? "Đã đóng ĐK" : "Closed" }
        let hours = Int(seconds / 3600)
        if hours < 1 {
            let minutes = max(1, Int(seconds / 60))
            return isVI ? "Đóng sau \(minutes) phút" : "Closes in \(minutes)m"
        }
        if hours < 48 { return isVI ? "Đóng sau \(hours) giờ" : "Closes in \(hours)h" }
        return isVI ? "Đóng sau \(hours / 24) ngày" : "Closes in \(hours / 24)d"
    }

    static func timeRange(start: String?, end: String?) -> String {
        let s = start.map { String($0.prefix(5)) } ?? ""
        let e = end.map { String($0.prefix(5)) } ?? ""
        if !s.isEmpty && !e.isEmpty { return "\(s) – \(e)" }
        return s.isEmpty ? e : s
    }
}
