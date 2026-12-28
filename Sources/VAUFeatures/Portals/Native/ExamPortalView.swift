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
            let (openAlerts, updated) = data.detectNewOpenExamRegistrationAlerts(
                previousKnownIDs: previous,
                enabled: enabled,
                now: now
            )
            await preferencesStore.saveKnownExamOpenPeriodIDs(updated, forAccount: accountKey)

            let previousStatuses = await preferencesStore.loadKnownExamStatuses(forAccount: accountKey)
            let (statusAlerts, updatedStatuses) = data.detectExamStatusChangeAlerts(
                previousStatuses: previousStatuses,
                enabled: enabled,
                now: now
            )
            await preferencesStore.saveKnownExamStatuses(updatedStatuses, forAccount: accountKey)

            let combined = openAlerts + statusAlerts
            if !combined.isEmpty {
                try? await platformBridge.postImmediateExamPortalNotifications(combined)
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
    ) async throws -> ExamRegistrationReceipt {
        let receipt = try await endpoints.createExamRegistration(
            courseSectionID: courseSectionID,
            examPeriodID: examPeriodID,
            examSkillCode: examSkillCode,
            slotID: slotID,
            examDate: examDate,
            startTime: startTime,
            endTime: endTime
        )
        await load(force: true)
        return receipt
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
    @State private var showsSearch = false
    @State private var showsCompleted = false
    @FocusState private var searchFocused: Bool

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

                    ExamNextCard(
                        exam: ExamClock.nextExam(in: store.overview.registrations),
                        language: language,
                        onFocusRoom: onFocusRoom,
                        onOpenSchedule: {
                            hapticTick += 1
                            store.selectedTab = .schedule
                        }
                    )
                    .vauEntrance(visible: hasAppeared, index: 0)

                    ExamPortalTabBar(
                        tab: $store.selectedTab,
                        upcomingCount: store.overview.registrations.filter { !$0.isCompletedSession }.count,
                        openCount: store.openRegistrationCount,
                        scoreCount: store.overview.reviewableResults.count,
                        language: language
                    )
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
                onBooked: { receipt in
                    toasts.show(ExamPortalPresentation.bookingToastMessage(for: receipt, language: language))
                },
                onOpenSchedule: {
                    hapticTick += 1
                    store.selectedTab = .schedule
                }
            )
        }
        .sheet(item: $directBookingPeriod) { period in
            ExamSlotBookingSheet(
                period: period,
                store: store,
                language: language,
                onBooked: { receipt in
                    toasts.show(ExamPortalPresentation.bookingToastMessage(for: receipt, language: language))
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
            termAndSearchRow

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

    private var searchPlaceholder: String {
        let isVI = language != .en
        switch store.selectedTab {
        case .schedule: return isVI ? "Tìm môn, phòng, số máy…" : "Search course, room, seat…"
        case .register: return isVI ? "Tìm học phần…" : "Search courses…"
        case .results: return isVI ? "Tìm môn đã có điểm…" : "Search scored courses…"
        }
    }

    private var termLabel: String {
        let isVI = language != .en
        if let semID = store.selectedSemesterID,
           let sem = store.overview.semesters.first(where: { $0.id == semID }) {
            if let year = sem.academicYearName, !year.isEmpty, !sem.name.contains(year) {
                return "\(sem.name) · \(year)"
            }
            return sem.name
        }
        if let yearID = store.selectedYearID,
           let year = store.overview.academicYears.first(where: { $0.id == yearID }) {
            return isVI ? "Năm học \(year.name)" : year.name
        }
        return isVI ? "Mọi học kỳ" : "All terms"
    }

    private func selectTerm(yearID: String?, semesterID: String?) {
        hapticTick += 1
        store.selectedYearID = yearID
        store.selectedSemesterID = semesterID
        Task { await store.load(force: true) }
    }

    @ViewBuilder
    private func menuLabel(_ text: String, checked: Bool) -> some View {
        if checked {
            Label(text, systemImage: "checkmark")
        } else {
            Text(text)
        }
    }

    @ViewBuilder
    private var termAndSearchRow: some View {
        let isVI = language != .en
        let years = store.overview.academicYears
        let semesters = store.overview.semesters
        let orphanSemesters = semesters.filter { sem in !years.contains { $0.id == sem.academicYearID } }

        HStack(spacing: 8) {
            if !years.isEmpty || !semesters.isEmpty {
                Menu {
                    Button {
                        selectTerm(yearID: nil, semesterID: nil)
                    } label: {
                        menuLabel(
                            isVI ? "Mọi học kỳ" : "All terms",
                            checked: store.selectedYearID == nil && store.selectedSemesterID == nil
                        )
                    }
                    ForEach(years) { year in
                        Section(year.name) {
                            Button {
                                selectTerm(yearID: year.id, semesterID: nil)
                            } label: {
                                menuLabel(
                                    isVI ? "Cả năm \(year.name)" : "Whole \(year.name)",
                                    checked: store.selectedYearID == year.id && store.selectedSemesterID == nil
                                )
                            }
                            ForEach(semesters.filter { $0.academicYearID == year.id }) { sem in
                                Button {
                                    selectTerm(yearID: year.id, semesterID: sem.id)
                                } label: {
                                    menuLabel(sem.name, checked: store.selectedSemesterID == sem.id)
                                }
                            }
                        }
                    }
                    ForEach(orphanSemesters) { sem in
                        Button {
                            selectTerm(yearID: sem.academicYearID, semesterID: sem.id)
                        } label: {
                            menuLabel(sem.name, checked: store.selectedSemesterID == sem.id)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.accentBlue)
                        Text(termLabel)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                        if store.isRefreshing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.tertiaryInk)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(palette.surface, in: Capsule())
                    .contentShape(Capsule())
                }
                .accessibilityLabel(isVI ? "Chọn học kỳ: \(termLabel)" : "Term: \(termLabel)")
            }

            Spacer(minLength: 0)

            Button {
                hapticTick += 1
                withAnimation(reduceMotion ? nil : VAUAnimation.snappy) {
                    showsSearch.toggle()
                    if !showsSearch { store.searchQuery = "" }
                }
            } label: {
                Image(systemName: showsSearch ? "xmark" : "magnifyingglass")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(store.searchQuery.isEmpty ? palette.primaryInk : palette.accentBlue)
                    .frame(width: 36, height: 36)
                    .background(palette.surface, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityLabel(showsSearch ? (isVI ? "Đóng tìm kiếm" : "Close search") : (isVI ? "Tìm kiếm" : "Search"))
        }

        if showsSearch {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.footnote)
                    .foregroundStyle(palette.tertiaryInk)
                TextField(searchPlaceholder, text: $store.searchQuery)
                    .font(.subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .autocorrectionDisabled()
                    .focused($searchFocused)
                    .submitLabel(.search)
                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .transition(.move(edge: .top).combined(with: .opacity))
            .onAppear { searchFocused = true }
        }
    }

    // MARK: - Tab 1: Exam Schedule

    @ViewBuilder
    private var scheduleTabContent: some View {
        let isVI = language != .en
        let items = store.filteredRegistrations
        let upcoming = items
            .filter { !$0.isCompletedSession }
            .sorted { ($0.resolvedStartDate() ?? .distantFuture) < ($1.resolvedStartDate() ?? .distantFuture) }
        let done = items
            .filter(\.isCompletedSession)
            .sorted { ($0.resolvedStartDate() ?? .distantPast) > ($1.resolvedStartDate() ?? .distantPast) }

        if items.isEmpty {
            VAUEmptyStateView(
                systemImage: "calendar.badge.clock",
                title: store.searchQuery.isEmpty
                    ? (isVI ? "Chưa có lịch thi" : "No exams yet")
                    : (isVI ? "Không tìm thấy ca thi" : "No matching exams"),
                message: store.searchQuery.isEmpty
                    ? (isVI
                        ? "Ca thi, phòng thi và số máy của học kỳ đã chọn sẽ hiện ở đây."
                        : "Exams, rooms and seats for the selected term appear here.")
                    : nil
            )
        } else {
            if !upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(ExamDayGroup.group(upcoming).enumerated()), id: \.element.id) { idx, day in
                        HStack(alignment: .top, spacing: 10) {
                            ExamDayStamp(isoDate: day.date, language: language)
                                .padding(.top, 10)
                            VStack(spacing: 10) {
                                ForEach(day.exams) { exam in
                                    ExamTicketRow(exam: exam, language: language, onFocusRoom: onFocusRoom)
                                }
                            }
                        }
                        .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                    }
                }
            }

            if !done.isEmpty {
                completedSection(done, alwaysOpen: upcoming.isEmpty)
            }
        }
    }

    private func publishedResult(for exam: ExamRegistrationItem) -> ExamReviewableResultItem? {
        let results = store.overview.reviewableResults
        if let match = results.first(where: { $0.examRegistrationID == exam.id }) { return match }
        let day = exam.examDate.map { String($0.prefix(10)) }
        return results.first {
            $0.courseSectionCode == exam.courseSectionCode
                && ($0.examPeriodName == exam.examPeriodName || ($0.examDate.map { String($0.prefix(10)) } == day && day != nil))
        }
    }

    /// Completed exams read as a logbook: grouped by month, each line ending in the
    /// published score, so "đã thi" and "có điểm chưa" are answered in one place.
    private func completedSection(_ done: [ExamRegistrationItem], alwaysOpen: Bool) -> some View {
        let isVI = language != .en
        let scored = done.filter { publishedResult(for: $0) != nil }.count
        let expanded = alwaysOpen || showsCompleted
        let months = ExamMonthGroup.group(done)

        return VStack(alignment: .leading, spacing: 12) {
            Button {
                guard !alwaysOpen else { return }
                hapticTick += 1
                withAnimation(reduceMotion ? nil : VAUAnimation.snappy) { showsCompleted.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(isVI ? "Đã thi" : "Completed")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                        Text("\(done.count)")
                            .font(.title3.monospacedDigit())
                            .foregroundStyle(palette.tertiaryInk)
                            .contentTransition(reduceMotion ? .opacity : .numericText())
                        Spacer(minLength: 4)
                        if !alwaysOpen {
                            VAUIcon("chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(palette.secondaryInk)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                    }
                    HStack(spacing: 10) {
                        ScoreScale(fraction: hasAppeared ? Double(scored) / Double(max(done.count, 1)) : 0)
                        Text(isVI ? "\(scored)/\(done.count) có điểm" : "\(scored)/\(done.count) scored")
                            .font(VAUType.code)
                            .foregroundStyle(palette.secondaryInk)
                            .fixedSize()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(alwaysOpen ? [] : .isButton)

            if expanded {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(months.enumerated()), id: \.element.id) { idx, month in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(month.title(language: language))
                                .font(VAUType.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                                .padding(.leading, 4)
                            VStack(spacing: 0) {
                                ForEach(Array(month.exams.enumerated()), id: \.element.id) { rowIndex, exam in
                                    if rowIndex > 0 { ObsidianDivider(inset: 70) }
                                    completedRow(exam)
                                }
                            }
                            .background(palette.surface, in: .rect(cornerRadius: 22))
                        }
                        .vauEntrance(visible: hasAppeared, index: min(idx + 1, 6))
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.top, 4)
    }

    private func completedRow(_ exam: ExamRegistrationItem) -> some View {
        let isVI = language != .en
        let parts = ExamClock.dateParts(exam.examDate ?? "", language: language)
        let isFinal = exam.examSessionType?.uppercased() == "FINAL"
        let tone = isFinal ? palette.accentCopper : palette.accentBlue
        let session = ExamPortalPresentation.sessionTypeLabel(exam.examSessionType, sitting: exam.sittingNumber, language: language)
        let detail = [
            exam.examStartTime.map { String($0.prefix(5)) },
            RoomCodeNormalizer.displayCode(for: exam.roomName) ?? exam.roomName,
        ]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
        let result = publishedResult(for: exam)
        let score = result.flatMap { $0.finalScore ?? $0.originalScore }

        return Button {
            guard result != nil else { return }
            hapticTick += 1
            withAnimation(reduceMotion ? nil : VAUAnimation.snappy) {
                store.searchQuery = exam.courseSectionName
                showsSearch = true
                store.selectedTab = .results
            }
        } label: {
            HStack(spacing: 12) {
                Capsule()
                    .fill(tone)
                    .frame(width: 3, height: 34)
                VStack(spacing: 0) {
                    Text(parts.day)
                        .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(palette.primaryInk)
                    Text(parts.weekday)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(palette.tertiaryInk)
                }
                .frame(width: 30)

                VStack(alignment: .leading, spacing: 3) {
                    Text(exam.courseSectionName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        if let session {
                            Text(session)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tone)
                        }
                        if !detail.isEmpty {
                            Text(detail)
                                .font(VAUType.code)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let score {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(String(format: "%.1f", score))
                            .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(palette.primaryInk)
                        if let letter = result?.letterGrade, !letter.isEmpty {
                            Text(letter)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(score < 5 ? palette.danger : palette.secondaryInk)
                        }
                    }
                } else {
                    Text(isVI ? "Chờ điểm" : "Pending")
                        .font(VAUType.code)
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable(scale: 0.985))
        .disabled(result == nil)
        .accessibilityHint(result == nil ? "" : (isVI ? "Xem điểm môn này" : "Show this score"))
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
                    ? "Courses that open exam slot booking for the selected term appear here."
                    : "Học phần có mở chọn ca thi trong học kỳ đã chọn sẽ hiện ở đây."
            )
        } else if !groups.isEmpty {
            let isVI = language != .en
            let needsAction = groups.filter { courseStage($0) == .needsBooking }
            let pending = groups.filter { courseStage($0) == .pendingApproval }
            let booked = groups.filter { courseStage($0) == .booked }
            let closed = groups.filter { courseStage($0) == .closed }

            VStack(alignment: .leading, spacing: 18) {
                courseSection(
                    title: isVI ? "Cần chọn ca" : "Needs a slot",
                    tint: palette.success,
                    courses: needsAction,
                    entranceOffset: 0
                )
                courseSection(
                    title: isVI ? "Chờ duyệt" : "Pending approval",
                    tint: palette.warning,
                    courses: pending,
                    entranceOffset: 1
                )
                courseSection(
                    title: isVI ? "Đã chốt ca" : "Approved",
                    tint: palette.accentBlue,
                    courses: booked,
                    entranceOffset: 2
                )
                courseSection(
                    title: isVI ? "Đã đóng đăng ký" : "Closed",
                    tint: palette.tertiaryInk,
                    courses: closed,
                    entranceOffset: 3
                )
            }
        }
    }

    private enum CourseStage { case needsBooking, pendingApproval, booked, closed }

    private func courseStage(_ course: ExamCoursePeriodGroup) -> CourseStage {
        let periods = store.periods(for: course.courseSectionID)
        if periods.contains(where: \.canBookSlotNow)
            || (periods.isEmpty && course.hasOpenRegistration) {
            return .needsBooking
        }
        if periods.contains(where: \.isPendingApproval) {
            return .pendingApproval
        }
        if periods.contains(where: \.hasActiveRegistration) {
            return .booked
        }
        return .closed
    }

    @ViewBuilder
    private func courseSection(title: String, tint: Color, courses: [ExamCoursePeriodGroup], entranceOffset: Int) -> some View {
        if !courses.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(tint).frame(width: 6, height: 6)
                    Text(title)
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)
                    Text("\(courses.count)")
                        .font(VAUType.code)
                        .foregroundStyle(palette.tertiaryInk)
                }
                .padding(.leading, 4)

                VStack(spacing: 0) {
                    ForEach(Array(courses.enumerated()), id: \.element.id) { idx, course in
                        if idx > 0 { ObsidianDivider(inset: 14) }
                        courseGroupRow(course)
                    }
                }
                .background(palette.surface, in: .rect(cornerRadius: 22))
            }
            .vauEntrance(visible: hasAppeared, index: min(entranceOffset + 2, 6))
        }
    }

    /// Each course shows its exam sittings as legs of one route: booked legs carry
    /// their date, open legs their deadline, closed legs fade out.
    private func courseGroupRow(_ course: ExamCoursePeriodGroup) -> some View {
        let isVI = language != .en
        let periods = store.periods(for: course.courseSectionID)
            .sorted { ($0.startDate ?? "") < ($1.startDate ?? "") }
        let stage = courseStage(course)
        let hasExplicitApproval = periods.contains { $0.approvalStatus == .approved || $0.approvalStatus == .completed }
        let status: (String, Color) = switch stage {
        case .needsBooking: (isVI ? "Chọn ca" : "Pick slot", palette.success)
        case .pendingApproval: (isVI ? "Chờ duyệt" : "Pending", palette.warning)
        case .booked:
            (
                hasExplicitApproval
                    ? (isVI ? "Đã duyệt" : "Approved")
                    : (isVI ? "Đã chốt" : "Booked"),
                palette.accentBlue
            )
        case .closed: (isVI ? "Đã đóng" : "Closed", palette.tertiaryInk)
        }

        return Button {
            hapticTick += 1
            selectedCourseGroup = course
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(course.courseSectionName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(
                            [course.courseSectionCode, course.semesterName]
                                .compactMap { $0 }
                                .filter { !$0.isEmpty }
                                .joined(separator: " · ")
                        )
                        .font(VAUType.code)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        Text(status.0)
                            .font(VAUType.code)
                            .foregroundStyle(status.1)
                        VAUIcon.disclosure
                    }
                }

                if periods.isEmpty {
                    Text(isVI ? "\(course.periodCount) đợt thi · chạm để xem" : "\(course.periodCount) sittings · tap to view")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryInk)
                } else {
                    HStack(spacing: 6) {
                        ForEach(periods) { period in
                            ExamSittingLeg(period: period, language: language)
                        }
                    }
                }
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable(scale: 0.985))
        .accessibilityLabel("\(course.courseSectionName), \(status.0)")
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
                    if period.canRebookAfterRejectionOrCancellation {
                        let rejected = period.approvalStatus == .rejected
                        Text(
                            rejected
                                ? (isVI ? "Đơn trước bị từ chối · Chạm để đăng ký lại" : "Previous slot rejected · Tap to re-book")
                                : (isVI ? "Ca trước đã hủy · Chạm để đăng ký lại" : "Previous slot cancelled · Tap to re-book")
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(rejected ? palette.danger : palette.warning)
                        .lineLimit(1)
                    }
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
        let isVI = language != .en
        let results = store.filteredResults
        let scores = results.compactMap { $0.finalScore ?? $0.originalScore }

        if !scores.isEmpty {
            resultsSummary(results: results, scores: scores)
        }

        if !store.overview.reviewRequests.isEmpty {
            SectionHeader(
                isVI ? "Đơn phúc khảo" : "Review Requests",
                subtitle: "\(store.overview.reviewRequests.count)"
            )
            VStack(spacing: 0) {
                ForEach(Array(store.overview.reviewRequests.enumerated()), id: \.element.id) { idx, req in
                    if idx > 0 { ObsidianDivider(inset: 14) }
                    reviewRequestRow(req)
                }
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous))
        }

        SectionHeader(
            isVI ? "Điểm đã công bố" : "Published Scores",
            subtitle: "\(results.count)"
        )

        if results.isEmpty {
            VAUEmptyStateView(
                systemImage: "doc.text.magnifyingglass",
                title: isVI ? "Chưa có điểm thi được công bố" : "No published exam scores"
            )
        } else {
            VStack(spacing: 0) {
                ForEach(Array(results.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 { ObsidianDivider(inset: 14) }
                    resultRow(item)
                }
            }
            .background(palette.surface, in: .rect(cornerRadius: 22))
            .vauEntrance(visible: hasAppeared, index: 2)
        }
    }

    private func resultsSummary(results: [ExamReviewableResultItem], scores: [Double]) -> some View {
        let isVI = language != .en
        let average = scores.reduce(0, +) / Double(scores.count)
        let passed = scores.filter { $0 >= 5 }.count
        let reviewable = results.filter { $0.canSubmitReview && !$0.alreadyRequested }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                VAUIcon("chart.bar")
                    .symbolVariant(.fill)
                    .font(.body)
                    .frame(width: 22, height: 22)
                    .foregroundStyle(palette.accentBlue)
                Text(isVI ? "Điểm thi trung bình" : "Average exam score")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                Spacer(minLength: 0)
            }
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Text(hasAppeared ? String(format: "%.2f", average) : "—")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .tracking(-1)
                    .foregroundStyle(palette.primaryInk)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                Text("/ 10")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)
            }
            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: hasAppeared)

            ScoreScale(fraction: hasAppeared ? average / 10 : 0)

            VStack(alignment: .leading, spacing: 3) {
                Text(isVI ? "\(passed)/\(scores.count) môn đạt" : "\(passed)/\(scores.count) passed")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(passed == scores.count ? palette.success : palette.primaryInk)
                if reviewable > 0 {
                    Text(isVI ? "\(reviewable) môn còn phúc khảo được" : "\(reviewable) still open for review")
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            }
        }
        .padding(.vertical, 15)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .vauEntrance(visible: hasAppeared, index: 1)
    }

    private func resultRow(_ item: ExamReviewableResultItem) -> some View {
        let isVI = language != .en
        let score = item.finalScore ?? item.originalScore
        let failing = (score ?? 10) < 5
        let meta = [
            ExamPortalPresentation.sessionTypeLabel(item.sessionType, sitting: nil, language: language),
            item.examPeriodName,
            item.examDate.map { ExamPortalPresentation.formatDate($0) },
        ]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
        let revised: String? = {
            guard let original = item.originalScore, let final = item.finalScore, abs(original - final) > 0.001 else { return nil }
            return "\(String(format: "%.1f", original)) → \(String(format: "%.1f", final))"
        }()
        let accuracy: String? = {
            guard let correct = item.correctAnswers, let total = item.totalQuestions, total > 0 else { return nil }
            return isVI ? "\(correct)/\(total) câu đúng" : "\(correct)/\(total) correct"
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.courseSectionName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(score.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.primaryInk)
                    if let letter = item.letterGrade, !letter.isEmpty {
                        Text(letter)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(failing ? palette.danger : palette.secondaryInk)
                    }
                }
            }

            if let score {
                ScoreScale(fraction: hasAppeared ? score / 10 : 0)
            }

            let hasFooter = accuracy != nil || revised != nil || item.alreadyRequested || item.canSubmitReview
            if hasFooter {
                HStack(spacing: 10) {
                    if let accuracy {
                        Text(accuracy)
                            .font(VAUType.code)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    if let revised {
                        Text(revised)
                            .font(VAUType.code)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    Spacer(minLength: 4)
                    reviewAction(item)
                }
            }
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func reviewAction(_ item: ExamReviewableResultItem) -> some View {
        let isVI = language != .en
        if item.alreadyRequested {
            Text(isVI ? "Đã gửi phúc khảo" : "Review sent")
                .font(VAUType.code)
                .foregroundStyle(palette.accentCopper)
        } else if item.canSubmitReview {
            Button {
                hapticTick += 1
                reviewTarget = item
            } label: {
                Label(isVI ? "Phúc khảo" : "Review", systemImage: "arrow.up.right")
                    .font(VAUType.code)
                    .foregroundStyle(palette.accentBlue)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func reviewRequestRow(_ req: ExamReviewRequestItem) -> some View {
        let isVI = language != .en
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(req.courseSectionName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(2)
                Text(
                    [req.courseSectionCode, req.examPeriodName]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                if let original = req.originalScore {
                    HStack(spacing: 6) {
                        Text(String(format: "%.1f", original))
                            .foregroundStyle(palette.secondaryInk)
                        if let reviewed = req.reviewedScore {
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.tertiaryInk)
                            Text(String(format: "%.1f", reviewed))
                                .foregroundStyle(reviewed > original ? palette.success : palette.primaryInk)
                        }
                    }
                    .font(.footnote.weight(.semibold).monospacedDigit())
                }
                if let reason = req.reason, !reason.isEmpty {
                    Text("“\(reason)”")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(3)
                }
                if req.canCancel {
                    Button(role: .destructive) {
                        pendingCancelReview = req
                    } label: {
                        Text(isVI ? "Hủy đơn" : "Cancel request")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.danger)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 6)
            Text(req.status)
                .font(.caption2.weight(.bold))
                .foregroundStyle(palette.accentCopper)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(palette.subtleCopperFill, in: Capsule())
                .lineLimit(1)
        }
        .padding(14)
    }

    private var examGuideSheet: some View {
        let isVI = language != .en
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(palette.accentBlue)
                            .frame(width: 52, height: 52)
                            .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(isVI ? "Thi trắc nghiệm trên máy" : "Computer-based exams")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                        Text(
                            isVI
                                ? "Bài thi trắc nghiệm trực tuyến tại VAU bắt buộc làm trên Safe Exam Browser (SEB), trên máy tính tại phòng thi."
                                : "Online MCQ exams at VAU run only inside Safe Exam Browser (SEB) on the exam room's computers."
                        )
                        .font(.callout)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(spacing: 0) {
                        guideRow(
                            icon: "shield.lefthalf.filled",
                            title: "Safe Exam Browser",
                            detail: isVI ? "Đề thi chỉ mở được trong SEB, không dùng trình duyệt khác." : "The paper opens only inside SEB."
                        )
                        ObsidianDivider(inset: 52)
                        guideRow(
                            icon: "desktopcomputer",
                            title: isVI ? "Ngồi đúng số máy" : "Use your assigned seat",
                            detail: isVI ? "Số máy được xếp in trên thẻ ca thi ở tab Lịch thi." : "Your seat number is printed on the exam ticket."
                        )
                        ObsidianDivider(inset: 52)
                        guideRow(
                            icon: "map",
                            title: isVI ? "Tìm phòng thi" : "Find the room",
                            detail: isVI ? "Chạm mã phòng trên thẻ ca thi để mở bản đồ chỉ đường." : "Tap the room code to open campus directions."
                        )
                    }
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Button {
                        let url = environment.examPortalBaseURL.appending(path: "user-guide")
                        Task { _ = await platformBridge.openExternalURL(url) }
                    } label: {
                        HStack {
                            Text(isVI ? "Tài liệu hướng dẫn chính thức" : "Official exam guide")
                                .font(.body.weight(.semibold))
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.bold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(isVI ? "Hướng dẫn thi" : "Exam Guide")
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
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func guideRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(palette.accentBlue)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func applyRequestedTab(_ tab: ExamPortalInitialTab) {
        switch tab {
        case .schedule: store.selectedTab = .schedule
        case .register: store.selectedTab = .register
        case .results: store.selectedTab = .results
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
    let onBooked: (ExamRegistrationReceipt) -> Void
    let onOpenSchedule: () -> Void

    @State private var periods: [ExamAvailablePeriodItem] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var bookingPeriod: ExamAvailablePeriodItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(course.courseSectionName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(
                            [course.courseSectionCode, course.semesterName]
                                .compactMap { $0 }
                                .filter { !$0.isEmpty }
                                .joined(separator: " · ")
                        )
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                    }
                    .padding(.bottom, 4)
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
                            periodCard(period)
                        }
                    }
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Exam periods" : "Các đợt thi")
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
                    onBooked: { receipt in
                        onBooked(receipt)
                        Task { await reload() }
                    }
                )
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func periodCard(_ period: ExamAvailablePeriodItem) -> some View {
        let isVI = language != .en
        let activeBooked = period.hasActiveRegistration
        let isPending = period.isPendingApproval
        let statusVisual: (text: String, tint: Color) = {
            if let approval = period.approvalStatus {
                switch approval {
                case .pending:
                    return (isVI ? "Chờ duyệt" : "Pending approval", palette.warning)
                case .approved:
                    return (isVI ? "Đã duyệt" : "Approved", palette.accentBlue)
                case .completed:
                    return (isVI ? "Đã hoàn thành" : "Completed", palette.success)
                case .rejected:
                    return (isVI ? "Từ chối" : "Rejected", palette.danger)
                case .cancelled:
                    return (isVI ? "Đã hủy" : "Cancelled", palette.warning)
                }
            }
            if activeBooked {
                return (isVI ? "Đã đăng ký" : "Booked", palette.accentBlue)
            }
            if period.canBookSlotNow {
                return (isVI ? "Đang mở" : "Open", palette.success)
            }
            return (isVI ? "Đã đóng" : "Closed", palette.tertiaryInk)
        }()
        let session = ExamPortalPresentation.sessionTypeLabel(period.sessionType, sitting: period.sittingNumber, language: language)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle().fill(statusVisual.tint).frame(width: 7, height: 7)
                Text(statusVisual.text)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusVisual.tint)
                if let session {
                    Text("· \(session)")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryInk)
                }
                Spacer(minLength: 4)
                if !period.canExam {
                    Text(isVI ? "Chưa đủ ĐK thi" : "Not eligible")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.danger)
                }
            }

            Text(period.examPeriodName)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.primaryInk)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                if let regStart = period.registrationStartDate, let regEnd = period.registrationEndDate {
                    infoLine(
                        icon: "door.left.hand.open",
                        label: isVI ? "Mở đăng ký" : "Registration",
                        value: "\(ExamPortalPresentation.formatShortDateTime(regStart)) – \(ExamPortalPresentation.formatShortDateTime(regEnd))"
                    )
                }
                if let s = period.startDate, let e = period.endDate {
                    infoLine(
                        icon: "calendar",
                        label: isVI ? "Thời gian thi" : "Exam window",
                        value: "\(ExamPortalPresentation.formatDate(s).prefix(5)) – \(ExamPortalPresentation.formatDate(e))"
                    )
                }
            }

            if activeBooked {
                bookedStub(period)
                if isPending {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "clock")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.warning)
                            .padding(.top, 1)
                        Text(
                            isVI
                                ? "Lịch thi chính thức sẽ có sau khung thời gian đăng ký thi từ 1–3 ngày."
                                : "Official exam schedule & room assignment will be published 1–3 days after registration closes."
                        )
                        .font(.caption)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 2)
                } else {
                    Button {
                        dismiss()
                        onOpenSchedule()
                    } label: {
                        HStack {
                            Text(isVI ? "Xem trên Lịch thi" : "View in Exam Schedule")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "arrow.right")
                                .font(.footnote.weight(.bold))
                        }
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, 14)
                        .frame(height: 42)
                        .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                    .padding(.top, 2)
                }
            } else if period.canBookSlotNow {
                if let note = period.bookedNote, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(period.approvalStatus == .rejected ? palette.danger : palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    bookingPeriod = period
                } label: {
                    HStack {
                        Text(
                            period.canRebookAfterRejectionOrCancellation
                                ? (isVI ? "Đăng ký lại ca thi" : "Re-register exam slot")
                                : (isVI ? "Chọn ngày & ca thi" : "Pick a date & slot")
                        )
                        .font(.subheadline.weight(.semibold))
                        Spacer()
                        if let end = period.registrationEndDate {
                            Text(ExamPortalPresentation.deadlineText(end, language: language))
                                .font(.caption.weight(.medium).monospacedDigit())
                                .opacity(0.8)
                        }
                        Image(systemName: "arrow.right")
                            .font(.footnote.weight(.bold))
                    }
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                    .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.obsidianPressable)
                .padding(.top, 2)
            } else if let reason = period.bookedNote ?? period.canRegisterReason ?? period.canExamReason, !reason.isEmpty {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(period.approvalStatus == .rejected ? palette.danger : palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func infoLine(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(palette.tertiaryInk)
                .frame(width: 16)
            Text(label)
                .font(.caption)
                .foregroundStyle(palette.secondaryInk)
            Spacer(minLength: 6)
            Text(value)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private func bookedStub(_ period: ExamAvailablePeriodItem) -> some View {
        let isVI = language != .en
        let room = RoomCodeNormalizer.displayCode(for: period.bookedRoomName) ?? period.bookedRoomName
        let seat = period.bookedComputerName.flatMap { $0.isEmpty ? nil : $0 }

        return HStack(alignment: .center, spacing: 14) {
            if let date = period.bookedDate {
                let parts = ExamClock.dateParts(date, language: language)
                VStack(spacing: 0) {
                    Text(parts.weekday)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.secondaryInk)
                    Text(parts.day)
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(palette.primaryInk)
                    Text(isVI ? "Th\(parts.month)" : parts.month)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.tertiaryInk)
                }
                .frame(width: 44)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(ExamPortalPresentation.timeRange(start: period.bookedStartTime, end: period.bookedEndTime))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                HStack(spacing: 6) {
                    if let room, !room.isEmpty {
                        Label(room, systemImage: "mappin.and.ellipse")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.accentBlue)
                    }
                    if let seat {
                        Label(isVI ? "Máy \(seat)" : "Seat \(seat)", systemImage: "desktopcomputer")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.accentCopper)
                    }
                    if (room == nil || room?.isEmpty == true), seat == nil, period.isPendingApproval {
                        Text(isVI ? "Chờ xếp phòng & số máy" : "Room & seat pending")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryInk)
                    }
                }
                if let note = period.bookedNote, !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
    let onBooked: (ExamRegistrationReceipt) -> Void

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
            let receipt = try await store.registerSlot(
                courseSectionID: period.courseSectionID,
                examPeriodID: period.examPeriodID,
                examSkillCode: period.examSkillCode,
                slotID: slot.examRegistrationSlotID,
                examDate: date,
                startTime: slot.startTime,
                endTime: slot.endTime
            )
            onBooked(receipt)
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
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.courseSectionName)
                                .font(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(result.courseSectionCode) · \(result.examPeriodName)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(2)
                            if let fee = result.fee, fee > 0 {
                                Text(language == .en ? "Fee \(ExamPortalPresentation.vnd(fee))" : "Lệ phí \(ExamPortalPresentation.vnd(fee))")
                                    .font(VAUType.code)
                                    .foregroundStyle(palette.accentCopper)
                            }
                        }
                        Spacer(minLength: 8)
                        HStack(alignment: .lastTextBaseline, spacing: 4) {
                            Text((result.finalScore ?? result.originalScore).map { String(format: "%.1f", $0) } ?? "—")
                                .font(.system(size: 34, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .tracking(-1)
                                .foregroundStyle(palette.primaryInk)
                            Text("/ 10")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(language == .en ? "Reason" : "Lý do phúc khảo")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primaryInk)
                            Spacer()
                            Text("\(reason.count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        TextEditor(text: $reason)
                            .frame(minHeight: 120)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(palette.primaryInk)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(quickReasons, id: \.self) { option in
                                Button {
                                    reason = reason.isEmpty ? option : reason + " " + option
                                } label: {
                                    Text(option)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(palette.secondaryInk)
                                        .multilineTextAlignment(.leading)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(palette.surface, in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)
                            }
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
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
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

    private var quickReasons: [String] {
        language == .en
            ? ["The score doesn't reflect my answers.", "I suspect a grading or entry error.", "My correct-answer count looks wrong."]
            : ["Điểm chưa phản ánh đúng bài làm của em.", "Em nghi có nhầm lẫn khi chấm hoặc nhập điểm.", "Số câu đúng chưa khớp với bài làm."]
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

enum ExamPortalPresentation {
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

    static func vnd(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        let value = formatter.string(from: NSNumber(value: Int(amount.rounded()))) ?? "\(Int(amount.rounded()))"
        return "\(value) đ"
    }

    static func timeRange(start: String?, end: String?) -> String {
        let s = start.map { String($0.prefix(5)) } ?? ""
        let e = end.map { String($0.prefix(5)) } ?? ""
        if !s.isEmpty && !e.isEmpty { return "\(s) – \(e)" }
        return s.isEmpty ? e : s
    }

    static func bookingToastMessage(for receipt: ExamRegistrationReceipt, language: AppLanguage) -> String {
        let isVI = language != .en
        switch receipt.status {
        case .pending:
            return isVI
                ? "Đã gửi đăng ký (Chờ duyệt) · Lịch thi sẽ có sau 1–3 ngày"
                : "Registered (Pending approval) · Schedule posts in 1–3 days"
        case .approved:
            return isVI
                ? "Đăng ký ca thi thành công · Đã duyệt"
                : "Exam slot registered · Approved"
        default:
            return isVI ? "Đăng ký ca thi thành công!" : "Exam slot registered!"
        }
    }

    static func eligibilityBadge(
        for exam: ExamRegistrationItem,
        language: AppLanguage,
        palette: VAUColorTokens
    ) -> (label: String, detail: String?, color: Color)? {
        guard !exam.isCompletedSession else { return nil }
        let isVI = language != .en
        if exam.registrationApprovalStatus == .pending {
            return (
                isVI ? "Chờ duyệt" : "Pending",
                isVI ? "Ca thi đang chờ phòng khảo thí duyệt" : "Waiting for exam office approval",
                palette.warning
            )
        }
        switch exam.eligibilityState {
        case .notApplicable:
            return nil
        case .pendingReview:
            return (
                isVI ? "Chờ xét ĐK" : "Pending review",
                isVI ? "Đang chờ xét điều kiện dự thi" : "Awaiting exam eligibility review",
                palette.warning
            )
        case .approved:
            return (isVI ? "Đã duyệt" : "Approved", nil, palette.accentBlue)
        case let .unpaidTuition(reason):
            return (isVI ? "Chưa đóng học phí" : "Tuition unpaid", reason, palette.danger)
        case let .banned(reason):
            return (isVI ? "Cấm thi" : "Banned", reason, palette.danger)
        }
    }
}
