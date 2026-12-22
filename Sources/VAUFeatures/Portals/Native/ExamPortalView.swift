import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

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

@Observable
final class ExamPortalStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private let endpoints: NativePortalEndpoints

    private(set) var state: LoadState = .idle
    private(set) var overview = ExamPortalOverview()
    private(set) var isRefreshing = false

    var selectedTab: ExamPortalTab = .schedule
    var selectedYearID: String?
    var selectedSemesterID: String?
    var searchQuery: String = ""

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var openRegistrationCount: Int {
        overview.courseGroups.filter(\.hasOpenRegistration).count
    }

    var availableSemesters: [ExamSemesterItem] {
        guard let selectedYearID else { return overview.semesters }
        return overview.semesters.filter { $0.academicYearID == selectedYearID }
    }

    var filteredRegistrations: [ExamRegistrationItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return overview.registrations }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return overview.registrations.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(item.courseSectionName) \(item.courseSectionCode) \(item.examPeriodName) \(item.roomName ?? "") \(item.computerName ?? "")"
            ).lowercased()
            return hay.contains(needle)
        }
    }

    var filteredCourseGroups: [ExamCoursePeriodGroup] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return overview.courseGroups }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return overview.courseGroups.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(item.courseSectionName) \(item.subjectName) \(item.courseSectionCode)"
            ).lowercased()
            return hay.contains(needle)
        }
    }

    var filteredResults: [ExamReviewableResultItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return overview.reviewableResults }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return overview.reviewableResults.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(item.courseSectionName) \(item.courseSectionCode) \(item.examPeriodName)"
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
        } catch {
            if state != .loaded {
                state = .failed(error.localizedDescription)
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
    private let onFocusRoom: ((String) -> Void)?

    @State private var hasAppeared = false
    @State private var selectedCourseGroup: ExamCoursePeriodGroup?
    @State private var reviewTarget: ExamReviewableResultItem?
    @State private var pendingCancelReview: ExamReviewRequestItem?
    @State private var showsSEBInfoSheet = false
    @State private var toastMessage: String?
    @State private var hapticTick = 0

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        language: AppLanguage = .vi,
        onFocusRoom: ((String) -> Void)? = nil
    ) {
        let endpoints = NativePortalEndpoints(
            environment: environment,
            cookieProvider: { scope, force in
                try await platformBridge.acquirePortalCookieHeader(for: scope, forceRefresh: force)
            }
        )
        self._store = State(initialValue: ExamPortalStore(endpoints: endpoints))
        self.environment = environment
        self.platformBridge = platformBridge
        self.language = language
        self.onFocusRoom = onFocusRoom
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                    FlightHeading(
                        language == .en ? "Exam Portal" : "Cổng thi VAU",
                        symbol: "checklist.checked"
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

            if let toastMessage {
                ObsidianCard(
                    padding: VAUSpacing.sm,
                    cornerRadius: VAURadius.pill,
                    elevated: true,
                    borderColor: palette.success.opacity(0.45)
                ) {
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(palette.success)
                        Text(toastMessage)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, VAUSpacing.xs)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.bottom, VAUSpacing.md)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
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
        .refreshable {
            await store.load(force: true)
        }
        .task {
            await store.load()
            hasAppeared = true
        }
        .sheet(item: $selectedCourseGroup) { course in
            ExamCoursePeriodsSheet(
                course: course,
                store: store,
                language: language,
                onBooked: {
                    showToast(language == .en ? "Exam slot registered!" : "Đăng ký ca thi thành công!")
                }
            )
        }
        .sheet(item: $reviewTarget) { result in
            ExamReviewComposerSheet(
                result: result,
                store: store,
                language: language,
                onSubmitted: {
                    showToast(language == .en ? "Review request submitted" : "Đã gửi đơn phúc khảo thành công")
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
                            showToast(language == .en ? "Review request cancelled" : "Đã hủy đơn phúc khảo")
                        } catch {
                            showToast(error.localizedDescription)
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
            Image(systemName: "magnifyingglass")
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
                    Image(systemName: "xmark.circle.fill")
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
        if !store.overview.academicYears.isEmpty {
            filterDropdownRow
        }

        let items = store.filteredRegistrations
        if items.isEmpty {
            VAUEmptyStateView(
                systemImage: "calendar.badge.clock",
                title: language == .en ? "No scheduled exams" : "Chưa có lịch thi",
                message: language == .en
                    ? "Your registered exam rooms and seats will appear here."
                    : "Các ca thi, phòng thi và số máy bạn đã đăng ký sẽ hiển thị tại đây."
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
                    accent: palette.accentBlue,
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
                    accent: palette.accentCopper,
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
                    if let format = exam.examFormatTitle ?? exam.examFormat, !format.isEmpty {
                        StatusPill(format, tone: .blue, compact: true, flexible: true)
                    }
                    StatusPill(
                        exam.canExam
                            ? (language == .en ? "Eligible" : "Đủ điều kiện")
                            : (language == .en ? "Ineligible" : "Chưa đủ ĐK"),
                        tone: exam.canExam ? .success : .danger,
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

                if exam.roomName != nil || exam.computerName != nil {
                    ObsidianDivider()
                    HStack(spacing: VAUSpacing.sm) {
                        if let room = exam.roomName, !room.isEmpty {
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
                    }
                }

                if let note = exam.documentNote, !note.isEmpty {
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
        let groups = store.filteredCourseGroups
        if groups.isEmpty {
            VAUEmptyStateView(
                systemImage: "list.bullet.clipboard",
                title: language == .en ? "No exam periods available" : "Chưa có đợt đăng ký thi",
                message: language == .en
                    ? "Your enrolled courses eligible for exam slot booking will appear here."
                    : "Các học phần mở đăng ký ca thi sẽ xuất hiện tại đây."
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { idx, course in
                    Button {
                        hapticTick += 1
                        selectedCourseGroup = course
                    } label: {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            HStack(spacing: VAUSpacing.sm) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        StatusPill(
                                            course.hasOpenRegistration
                                                ? (language == .en ? "Open" : "Đang mở ĐK")
                                                : (language == .en ? "Closed" : "Đã đóng ĐK"),
                                            tone: course.hasOpenRegistration ? .success : .neutral,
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

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.tertiaryInk)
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
                                    [item.courseSectionCode, item.examPeriodName, item.examSessionName]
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
                            Image(systemName: "arrow.up.right.square")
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

    private func dropdownCard(
        eyebrow: String,
        value: String,
        systemImage: String,
        accent: Color,
        active: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? accent : palette.secondaryInk)
                .frame(width: 28, height: 28)
                .background(
                    (active ? accent.opacity(0.16) : palette.elevatedSurface),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )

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

            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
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

    private func showToast(_ message: String) {
        withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if toastMessage == message {
                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                    toastMessage = nil
                }
            }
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
                                            period.isRegistered
                                                ? (language == .en ? "Registered" : "Đã đăng ký")
                                                : (period.canRegister ? (language == .en ? "Open" : "Mở đăng ký") : (language == .en ? "Closed" : "Đã đóng")),
                                            tone: period.isRegistered ? .blue : (period.canRegister ? .success : .neutral),
                                            compact: true
                                        )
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

                                    if period.isRegistered {
                                        VStack(alignment: .leading, spacing: 3) {
                                            if let d = period.bookedDate {
                                                let tr = ExamPortalPresentation.timeRange(start: period.bookedStartTime, end: period.bookedEndTime)
                                                Label("\(ExamPortalPresentation.formatDate(d)) \(tr)", systemImage: "calendar.badge.clock")
                                                    .vauTextStyle(.footnoteMedium)
                                                    .foregroundStyle(palette.primaryInk)
                                            }
                                            if let room = period.bookedRoomName {
                                                Label(
                                                    [room, period.bookedComputerName.map { "Máy \($0)" }].compactMap { $0 }.joined(separator: " · "),
                                                    systemImage: "desktopcomputer"
                                                )
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.accentBlue)
                                            }
                                        }
                                    } else if period.canRegister && period.canExam && !period.isLocked {
                                        Button {
                                            bookingPeriod = period
                                        } label: {
                                            HStack {
                                                Image(systemName: "calendar.badge.plus")
                                                Text(language == .en ? "Choose Exam Slot" : "Chọn ngày & ca thi")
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
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var pendingSelection: (date: String, slot: ExamAvailableDateSlot)?
    @State private var isBooking = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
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
                    } else if dateGroups.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "calendar.badge.exclamationmark",
                            title: language == .en ? "No available exam slots" : "Chưa có ca thi còn chỗ"
                        )
                    } else {
                        ForEach(dateGroups) { group in
                            SectionHeader(ExamPortalPresentation.formatDate(group.examDate))
                            VStack(spacing: VAUSpacing.xs) {
                                ForEach(group.timeSlots) { slot in
                                    let isFull = slot.remainingCapacity <= 0
                                    Button {
                                        pendingSelection = (group.examDate, slot)
                                    } label: {
                                        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(ExamPortalPresentation.timeRange(start: slot.startTime, end: slot.endTime))
                                                        .vauTextStyle(.bodyMedium)
                                                        .foregroundStyle(palette.primaryInk)
                                                    if let room = slot.roomName, !room.isEmpty {
                                                        Text(room)
                                                            .vauTextStyle(.timestamp)
                                                            .foregroundStyle(palette.secondaryInk)
                                                    }
                                                }
                                                Spacer()
                                                StatusPill(
                                                    isFull
                                                        ? (language == .en ? "Full" : "Hết chỗ")
                                                        : "\(language == .en ? "Left" : "Còn") \(slot.remainingCapacity)",
                                                    tone: isFull ? .danger : .success,
                                                    compact: true
                                                )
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
            .navigationTitle(language == .en ? "Choose Slot" : "Chọn ca thi")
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
                language == .en ? "Confirm exam slot registration?" : "Xác nhận đăng ký ca thi?",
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
                Text(
                    language == .en
                        ? "Once confirmed, this exam slot cannot be cancelled."
                        : "Lưu ý: Sau khi xác nhận đăng ký ca thi, hành động này sẽ không hủy được."
                )
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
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

    static func timeRange(start: String?, end: String?) -> String {
        let s = start.map { String($0.prefix(5)) } ?? ""
        let e = end.map { String($0.prefix(5)) } ?? ""
        if !s.isEmpty && !e.isEmpty { return "\(s) – \(e)" }
        return s.isEmpty ? e : s
    }
}
