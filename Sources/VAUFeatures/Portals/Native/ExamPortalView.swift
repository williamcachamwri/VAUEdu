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

    private let endpoints: NativePortalEndpoints
    private let preferencesStore: UserPreferencesStore?
    private let platformBridge: (any PlatformBridge)?
    private let accountKey: String?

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
        initialTab: ExamPortalTab = .schedule,
        preferencesStore: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        accountKey: String? = nil
    ) {
        self.endpoints = endpoints
        self.selectedTab = initialTab
        self.preferencesStore = preferencesStore
        self.platformBridge = platformBridge
        self.accountKey = accountKey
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
                language == .en ? "Open for Slot Booking" : "Đang mở đăng ký khung giờ",
                subtitle: "\(openPeriods.count)"
            )
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(openPeriods) { period in
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            HStack(spacing: VAUSpacing.xs) {
                                StatusPill(
                                    language == .en ? "Open Now" : "Đang mở ĐK",
                                    tone: .success,
                                    compact: true
                                )
                                if let sessionLabel = ExamPortalPresentation.sessionTypeLabel(
                                    period.sessionType,
                                    sitting: period.sittingNumber,
                                    language: language
                                ) {
                                    StatusPill(sessionLabel, tone: .blue, compact: true)
                                }
                                Spacer(minLength: 4)
                                if let end = period.registrationEndDate {
                                    Text(
                                        "\(language == .en ? "Closes" : "Hạn ĐK") \(ExamPortalPresentation.formatShortDateTime(end))"
                                    )
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.accentCopper)
                                }
                            }

                            Text(period.courseSectionName)
                                .vauTextStyle(.bodyMedium)
                                .foregroundStyle(palette.primaryInk)

                            Text("\(period.courseSectionCode) · \(period.examPeriodName)")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)

                            Button {
                                hapticTick += 1
                                directBookingPeriod = period
                            } label: {
                                HStack {
                                    VAUIcon("calendar.badge.plus")
                                    Text(language == .en ? "Pick Exam Time Slot" : "Chọn ngày & khung giờ thi")
                                        .vauTextStyle(.footnoteMedium)
                                }
                                .foregroundStyle(palette.onAccent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                            }
                            .buttonStyle(.obsidianPressable)
                            .padding(.top, 2)
                        }
                    }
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
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let period: ExamAvailablePeriodItem
    let store: ExamPortalStore
    let language: AppLanguage
    let onBooked: () -> Void

    @State private var dateGroups: [ExamAvailableDateGroup] = []
    @State private var selectedExamDate: String?
    @State private var onlyAvailableSlots = true
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var pendingSelection: (date: String, slot: ExamAvailableDateSlot)?
    @State private var isBooking = false

    private var visibleGroups: [ExamAvailableDateGroup] {
        let filteredByDate = selectedExamDate.map { date in
            dateGroups.filter { $0.examDate == date }
        } ?? dateGroups
        guard onlyAvailableSlots else { return filteredByDate }
        return filteredByDate.compactMap { group in
            let open = group.timeSlots.filter { $0.remainingCapacity > 0 }
            return open.isEmpty ? nil : ExamAvailableDateGroup(examDate: group.examDate, timeSlots: open)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(period.courseSectionName)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                            Text("\(period.courseSectionCode) · \(period.examPeriodName)")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                            Toggle(
                                language == .en ? "Available slots only" : "Chỉ hiện khung giờ còn chỗ",
                                isOn: $onlyAvailableSlots
                            )
                            .vauTextStyle(.footnoteMedium)
                            .tint(palette.accentBlue)
                            .padding(.top, 4)
                        }
                    }

                    if dateGroups.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: VAUSpacing.xs) {
                                dateFilterChip(label: language == .en ? "All days" : "Tất cả ngày", value: nil)
                                ForEach(dateGroups) { group in
                                    dateFilterChip(label: ExamPortalPresentation.formatDate(group.examDate), value: group.examDate)
                                }
                            }
                        }
                    }

                    if isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }.padding(.vertical, VAUSpacing.xl)
                    } else if let errorMessage {
                        VAUErrorRetryView(
                            title: L10n.string("common.error", language: language),
                            message: errorMessage,
                            retryTitle: L10n.string("common.retry", language: language)
                        ) {
                            Task { await loadSlots() }
                        }
                    } else if visibleGroups.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "calendar.badge.exclamationmark",
                            title: language == .en ? "No available exam slots" : "Chưa có khung giờ thi còn chỗ"
                        )
                    } else {
                        ForEach(visibleGroups) { group in
                            SectionHeader(ExamPortalPresentation.formatDate(group.examDate))
                            VStack(spacing: VAUSpacing.xs) {
                                ForEach(group.timeSlots) { slot in
                                    let isFull = slot.remainingCapacity <= 0
                                    Button {
                                        pendingSelection = (group.examDate, slot)
                                    } label: {
                                        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                                            VStack(alignment: .leading, spacing: 6) {
                                                HStack {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(ExamPortalPresentation.timeRange(start: slot.startTime, end: slot.endTime))
                                                            .vauTextStyle(.bodyMedium)
                                                            .foregroundStyle(palette.primaryInk)
                                                        if let room = slot.roomName, !room.isEmpty {
                                                            Label(room, systemImage: "mappin.and.ellipse")
                                                                .vauTextStyle(.timestamp)
                                                                .foregroundStyle(palette.accentBlue)
                                                        }
                                                    }
                                                    Spacer()
                                                    let capLabel: String = if isFull {
                                                        language == .en ? "Full" : "Hết chỗ"
                                                    } else if let total = slot.totalCapacity, total > 0 {
                                                        "\(language == .en ? "Left" : "Còn") \(slot.remainingCapacity)/\(total)"
                                                    } else {
                                                        "\(language == .en ? "Left" : "Còn") \(slot.remainingCapacity)"
                                                    }
                                                    StatusPill(capLabel, tone: isFull ? .danger : .success, compact: true)
                                                }
                                                if let note = slot.note, !note.isEmpty {
                                                    Text(note)
                                                        .vauTextStyle(.timestamp)
                                                        .foregroundStyle(palette.secondaryInk)
                                                }
                                            }
                                        }
                                    }
                                    .buttonStyle(.obsidianPressable)
                                    .disabled(isFull || isBooking)
                                    .opacity(isFull ? 0.55 : 1)
                                }
                            }
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Choose Time Slot" : "Chọn khung giờ thi")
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
            .task { await loadSlots() }
            .confirmationDialog(
                language == .en ? "Confirm exam slot registration?" : "Xác nhận đăng ký khung giờ thi?",
                isPresented: Binding(
                    get: { pendingSelection != nil },
                    set: { if !$0 { pendingSelection = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let sel = pendingSelection {
                    Button(language == .en ? "Confirm Registration" : "Chắc chắn đăng ký") {
                        Task { await book(date: sel.date, slot: sel.slot) }
                    }
                }
                Button(L10n.string("common.cancel", language: language), role: .cancel) {
                    pendingSelection = nil
                }
            } message: {
                if let sel = pendingSelection {
                    let dateStr = ExamPortalPresentation.formatDate(sel.date)
                    let timeStr = ExamPortalPresentation.timeRange(start: sel.slot.startTime, end: sel.slot.endTime)
                    Text(
                        language == .en
                            ? "\(period.courseSectionName) · \(dateStr) (\(timeStr)). Once confirmed, this exam slot cannot be cancelled."
                            : "\(period.courseSectionName) · \(dateStr) (\(timeStr)). Lưu ý: Sau khi xác nhận đăng ký ca thi, hành động này sẽ không hủy được."
                    )
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func dateFilterChip(label: String, value: String?) -> some View {
        let active = selectedExamDate == value
        return Button {
            selectedExamDate = value
        } label: {
            Text(label)
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(active ? palette.onAccent : palette.primaryInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? palette.accentBlue : palette.elevatedSurface, in: Capsule())
        }
        .buttonStyle(.obsidianPressable)
    }

    private func loadSlots() async {
        isLoading = true
        errorMessage = nil
        do {
            dateGroups = try await store.fetchDates(
                courseSectionID: period.courseSectionID,
                examPeriodID: period.examPeriodID,
                examSkillCode: period.examSkillCode,
                fromDate: period.startDate,
                toDate: period.endDate
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func book(date: String, slot: ExamAvailableDateSlot) async {
        isBooking = true
        errorMessage = nil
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
            errorMessage = error.localizedDescription
        }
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

    static func timeRange(start: String?, end: String?) -> String {
        let s = start.map { String($0.prefix(5)) } ?? ""
        let e = end.map { String($0.prefix(5)) } ?? ""
        if !s.isEmpty && !e.isEmpty { return "\(s) – \(e)" }
        return s.isEmpty ? e : s
    }
}
