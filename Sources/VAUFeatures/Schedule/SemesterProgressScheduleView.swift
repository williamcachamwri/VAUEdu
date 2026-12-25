import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

/// Full-Semester Progress Schedule (`/study/progress-schedule`) — 100% Native Obsidian & Flight port.
/// Combines `/bff/v1/academic/semesters`, `/academic/semester-schedule`,
/// `/academic/semester-registered-course-sections`, exam schedule by day, and tuition extension status.
public struct SemesterProgressScheduleView: View {
    private enum DisplayMode: String, CaseIterable {
        case weeklyGrid
        case byCourse
        case chronological

        func title(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .weeklyGrid: return isVI ? "Lịch tuần" : "Week"
            case .byCourse: return isVI ? "Theo môn" : "By Course"
            case .chronological: return isVI ? "Lịch trình" : "Timeline"
            }
        }
    }

    private enum TimelineFilter: String, CaseIterable {
        case all
        case classes
        case exams

        func title(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .all: return isVI ? "Tất cả" : "All"
            case .classes: return isVI ? "Lịch học" : "Classes"
            case .exams: return isVI ? "Lịch thi" : "Exams"
            }
        }
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let environment: AppEnvironment
    private let platformBridge: any PlatformBridge
    private let studentCode: String?
    private let language: AppLanguage
    private let onFocusRoom: (String) -> Void
    private let onOpenLMS: (String?) -> Void
    private let onOpenTuition: () -> Void
    private let onOpenCourseRegistration: (() -> Void)?

    @State private var overview: SemesterProgressOverview?
    @State private var selectedSemesterID: Int?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var displayMode: DisplayMode = .byCourse
    @State private var timelineFilter: TimelineFilter = .all
    @State private var searchText = ""
    @State private var expandedCourseIDs: Set<String> = []
    @State private var didSeedExpansion = false
    @Namespace private var modeNamespace

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        studentCode: String?,
        language: AppLanguage,
        onFocusRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String?) -> Void,
        onOpenTuition: @escaping () -> Void,
        onOpenCourseRegistration: (() -> Void)? = nil
    ) {
        self.environment = environment
        self.platformBridge = platformBridge
        self.studentCode = studentCode
        self.language = language
        self.onFocusRoom = onFocusRoom
        self.onOpenLMS = onOpenLMS
        self.onOpenTuition = onOpenTuition
        self.onOpenCourseRegistration = onOpenCourseRegistration
    }

    private var isVI: Bool { language == .vi }

    public var body: some View {
        VAURefreshScrollView(language: language, onRefresh: {
            await load(semesterId: selectedSemesterID)
        }) {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                if let ov = overview {
                    semesterHeader(ov)

                    if ov.hasTuitionExtension && !ov.hasPaidAllTuition {
                        tuitionExtensionAlert(count: ov.extendedCourseSectionCount)
                    }

                    modeSwitcher

                    switch displayMode {
                    case .weeklyGrid:
                        CourseRegistrationWeeklyGrid(
                            entries: ov.weeklyGridEntries(),
                            language: language,
                            onFocusRoom: onFocusRoom
                        )
                        .id(ov.selectedSemester?.id)

                    case .byCourse:
                        coursesSection(ov)

                    case .chronological:
                        chronologicalSection(ov)
                    }
                } else if isLoading {
                    loadingState
                } else if let errorMessage {
                    VAUErrorRetryView(
                        title: isVI ? "Không tải được lịch toàn kỳ" : "Couldn't load semester schedule",
                        message: errorMessage,
                        retryTitle: isVI ? "Thử lại" : "Retry"
                    ) {
                        Task { await load(semesterId: selectedSemesterID) }
                    }
                }
            }
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.sm)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
        .navigationTitle(isVI ? "Lịch học toàn kỳ" : "Semester schedule")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let onOpenCourseRegistration {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: onOpenCourseRegistration) {
                        Label(isVI ? "Đăng ký học phần" : "Registration", systemImage: "checklist")
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .vauSensoryFeedback(trigger: displayMode, style: .selection)
        .task {
            if overview == nil {
                await load(semesterId: nil)
            }
        }
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: displayMode)
    }

    // MARK: - Header & Controls

    private func semesterHeader(_ ov: SemesterProgressOverview) -> some View {
        let first = ov.classBlocks.map(\.startDate).filter { !$0.isEmpty }.min()
        let last = ov.classBlocks.map { $0.endDate.isEmpty ? $0.startDate : $0.endDate }.max()
        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack {
                Menu {
                    ForEach(ov.semesters.reversed()) { term in
                        Button {
                            guard term.id != ov.selectedSemester?.id else { return }
                            didSeedExpansion = false
                            searchText = ""
                            Task { await load(semesterId: term.id) }
                        } label: {
                            Text(term.name + (term.isActive ? (isVI ? " · Hiện tại" : " · Current") : ""))
                            if term.id == ov.selectedSemester?.id { Image(systemName: "checkmark") }
                        }
                    }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        Text(ov.selectedSemester?.name ?? (isVI ? "Chọn học kỳ" : "Semester"))
                            .font(VAUType.title).foregroundStyle(palette.primaryInk)
                        Image(systemName: "chevron.down").font(VAUType.subheadline)
                            .foregroundStyle(palette.accentBlue)
                    }
                    .frame(minHeight: 44)
                }
                .disabled(isLoading)
                Spacer(minLength: 0)
                if isLoading { ProgressView().controlSize(.small) }
            }
            Text(isVI ? "\(ov.totalCourseCount) học phần  ·  \(ov.totalCredits) tín chỉ  ·  \(ov.examBlocks.count) ca thi"
                      : "\(ov.totalCourseCount) courses  ·  \(ov.totalCredits) credits  ·  \(ov.examBlocks.count) exams")
                .font(VAUType.subheadline).foregroundStyle(palette.secondaryInk)
            if let first, let last, let from = RegistrationWeek.date(from: first),
               let to = RegistrationWeek.date(from: last), to > from {
                let fraction = Date.now.timeIntervalSince(from) / to.timeIntervalSince(from)
                VStack(spacing: VAUSpacing.xs) {
                    RunwayProgress(CGFloat(fraction), tint: palette.accentBlue)
                        .accessibilityLabel(isVI ? "Thời gian học đã qua" : "Teaching period elapsed")
                    HStack {
                        Text(CourseRegistrationWeeklyGrid.formatShortDate(first))
                        Spacer()
                        Text(CourseRegistrationWeeklyGrid.formatShortDate(last))
                    }
                    .font(VAUType.timestamp).foregroundStyle(palette.secondaryInk)
                }
                .padding(.top, VAUSpacing.xs)
            }
        }
    }

    private func tuitionExtensionAlert(count: Int) -> some View {
        Button(action: onOpenTuition) {
            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(palette.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isVI ? "Thông báo gia hạn học phí" : "Tuition Extension Notice")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                        Text(
                            isVI
                                ? "Có \(max(1, count)) lớp học phần áp dụng hạn gia hạn. Chạm để xem chi tiết hạn đóng học phí."
                                : "\(max(1, count)) section(s) have active tuition extension dates. Tap to review."
                        )
                        .font(.caption)
                        .foregroundStyle(palette.secondaryInk)
                    }
                    Spacer(minLength: 4)
                    VAUIcon.disclosure
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(palette.warning.opacity(0.45), lineWidth: 1)
            )
        }
        .buttonStyle(.obsidianPressable(scale: 0.985))
    }

    private var modeSwitcher: some View {
        HStack(spacing: 0) {
            ForEach(DisplayMode.allCases, id: \.self) { mode in
                let active = displayMode == mode
                Button { displayMode = mode } label: {
                    Text(mode.title(language: language))
                        .font(VAUType.subheadline)
                        .foregroundStyle(active ? palette.accentBlue : palette.secondaryInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            if active {
                                Capsule().fill(palette.accentBlue).frame(height: 3)
                                    .matchedGeometryEffect(id: "semester-tab", in: modeNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .background(alignment: .bottom) { ObsidianDivider() }
    }

    // MARK: - By Course Accordion Section

    private func coursesSection(_ ov: SemesterProgressOverview) -> some View {
        let allGroups = ov.groupedCourses()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups = query.isEmpty ? allGroups : allGroups.filter { g in
            g.subjectName.localizedStandardContains(query)
                || g.courseSectionCode.localizedStandardContains(query)
                || g.lecturerDisplay?.localizedStandardContains(query) == true
                || (g.classBlocks + g.examBlocks).contains { block in
                    (block.roomName ?? "").localizedStandardContains(query)
                        || (block.roomCode ?? "").localizedStandardContains(query)
                        || (block.lecturerName ?? "").localizedStandardContains(query)
                }
        }
        let allExpanded = !groups.isEmpty && groups.allSatisfy { expandedCourseIDs.contains($0.id) }

        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            HStack(spacing: 8) {
                searchField
                Button {
                    withAnimation(reduceMotion ? nil : VAUAnimation.snappy) {
                        if allExpanded {
                            expandedCourseIDs.removeAll()
                        } else {
                            expandedCourseIDs = Set(groups.map(\.id))
                        }
                    }
                } label: {
                    Image(systemName: allExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(VAUType.headline).foregroundStyle(palette.accentBlue)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(allExpanded ? (isVI ? "Thu gọn tất cả" : "Collapse all") : (isVI ? "Mở tất cả" : "Expand all"))
                .buttonStyle(.obsidianPressable)
            }

            if groups.isEmpty {
                ObsidianCard {
                    Text(isVI ? "Chưa có dữ liệu học phần trong học kỳ này." : "No courses recorded for this semester.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.md)
                }
            } else {
                ObsidianCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(groups) { group in
                            if group.id != groups.first?.id { ObsidianDivider(inset: VAUSpacing.md) }
                            courseGroupCard(group)
                        }
                    }
                }
            }
        }
    }

    private func courseGroupCard(_ group: SemesterCourseProgressGroup) -> some View {
        let expanded = expandedCourseIDs.contains(group.id)
        let blocks = (group.classBlocks + group.examBlocks).sorted {
            ($0.startDate, $0.periodFrom) < ($1.startDate, $1.periodFrom)
        }
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                    if expanded { expandedCourseIDs.remove(group.id) }
                    else { expandedCourseIDs.insert(group.id) }
                }
            } label: {
                HStack(spacing: VAUSpacing.sm) {
                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                        Text(group.subjectName).font(VAUType.headline).foregroundStyle(palette.primaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        let credits = isVI ? "\(group.credits) tín chỉ" : "\(group.credits) credits"
                        let meetings = isVI ? "\(group.meetingCount) buổi" : "\(group.meetingCount) sessions"
                        let exams = isVI ? "\(group.examBlocks.count) ca thi" : "\(group.examBlocks.count) exams"
                        Text([credits, group.meetingCount > 0 ? meetings : nil, group.examBlocks.isEmpty ? nil : exams]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(VAUType.footnoteMedium).foregroundStyle(palette.secondaryInk)
                        if group.classBlocks.isEmpty {
                            Text(group.sectionType.badgeLabel(language: language))
                                .font(VAUType.footnote).foregroundStyle(palette.warning)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(VAUType.footnoteMedium)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .foregroundStyle(expanded ? palette.accentBlue : palette.tertiaryInk)
                }
                .multilineTextAlignment(.leading)
                .padding(VAUSpacing.md).contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)
            if expanded {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    Text(group.courseSectionCode).font(VAUType.code).foregroundStyle(palette.secondaryInk)
                    if let lecturer = group.lecturerDisplay, !lecturer.isEmpty {
                        Label(lecturer, systemImage: "person")
                    }
                    if let start = group.progressStartDate, !start.isEmpty {
                        Label(dateSpan(start, group.progressEndDate), systemImage: "calendar")
                    }
                    ObsidianDivider().padding(.top, VAUSpacing.xs)
                    if blocks.isEmpty {
                        Text(isVI ? "Lớp này chưa có lịch chi tiết." : "No schedule published yet.")
                            .padding(.vertical, VAUSpacing.sm)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(blocks) { block in
                                if block.id != blocks.first?.id { ObsidianDivider(inset: VAUSpacing.xxl) }
                                scheduleBlockRow(block)
                            }
                        }
                    }
                    if group.courseSectionId > 0 {
                        Button { onOpenLMS(String(group.courseSectionId)) } label: {
                            HStack {
                                Label(isVI ? "Mở trên VAU LMS" : "Open in VAU LMS", systemImage: "graduationcap")
                                Spacer()
                                Image(systemName: "arrow.up.right")
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RegistrationLinkStyle())
                    }
                }
                .font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                .padding(.horizontal, VAUSpacing.md).padding(.bottom, VAUSpacing.sm)
                .transition(.opacity)
            }
        }
    }

    private func dateSpan(_ start: String, _ end: String?) -> String {
        let first = CourseRegistrationWeeklyGrid.formatShortDate(start)
        guard let end, !end.isEmpty, end.prefix(10) != start.prefix(10) else { return first }
        return first + " – " + CourseRegistrationWeeklyGrid.formatShortDate(end)
    }

    private func scheduleBlockRow(_ block: SemesterScheduleBlock) -> some View {
        let exam = [block.examTypeName ?? (isVI ? "Lịch thi" : "Exam"), block.examSkillName]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 0) {
            TeachingSessionRow(
                day: block.dayOfWeek, start: block.periodFrom, end: block.periodTo,
                dates: dateSpan(block.startDate, block.endDate), kind: block.visualKind,
                room: block.visualKind == .online ? (block.roomName ?? block.roomCode)
                    : (block.displayRoomCode ?? block.roomCode ?? block.roomName),
                language: language, onFocusRoom: onFocusRoom,
                examTime: block.examTime, description: block.isClassSchedule ? nil : exam,
                cancelled: block.isCancelledExam
            )
            if let note = block.note, !note.isEmpty {
                Text(note).font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                    .padding(.bottom, VAUSpacing.xs)
            }
        }
    }

    // MARK: - Chronological Timeline Section

    private func chronologicalSection(_ ov: SemesterProgressOverview) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let combined: [SemesterScheduleBlock] = {
            switch timelineFilter {
            case .all: return ov.classBlocks + ov.examBlocks
            case .classes: return ov.classBlocks
            case .exams: return ov.examBlocks
            }
        }()
        .filter { block in
            guard !query.isEmpty else { return true }
            return block.subjectName.lowercased().contains(query)
                || block.classGroupCode.lowercased().contains(query)
                || (block.displayRoomCode?.lowercased().contains(query) ?? false)
                || (block.lecturerName?.lowercased().contains(query) ?? false)
        }
        .sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            if lhs.dayOfWeek != rhs.dayOfWeek { return lhs.dayOfWeek < rhs.dayOfWeek }
            return lhs.periodFrom < rhs.periodFrom
        }

        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            searchField

            HStack(spacing: 6) {
                ForEach(TimelineFilter.allCases, id: \.self) { f in
                    let active = timelineFilter == f
                    Button {
                        timelineFilter = f
                    } label: {
                        Text(f.title(language: language))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(active ? palette.primaryInk : palette.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if combined.isEmpty {
                ObsidianCard {
                    Text(isVI ? "Không tìm thấy khung lịch phù hợp." : "No matching schedule entries.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.md)
                }
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(combined) { block in
                        ObsidianCard(padding: 12, cornerRadius: 16) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(block.subjectName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.primaryInk)
                                    Spacer(minLength: 4)
                                    Text(block.classGroupCode)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                scheduleBlockRow(block)
                            }
                        }
                    }
                }
            }
        }
    }

    private var searchField: some View {
        RegistrationSearch(text: $searchText, prompt: isVI ? "Tìm môn, phòng, giảng viên" : "Course, room or teacher")
    }

    private var loadingState: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<4, id: \.self) { _ in
                ObsidianCard(padding: 16, cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(width: 120, height: 12)
                        RoundedRectangle(cornerRadius: 6).fill(palette.elevatedSurface).frame(height: 18)
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(width: 210, height: 12)
                    }
                }
            }
        }
    }

    private func load(semesterId: Int?) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let endpoints = CourseRegistrationEndpoints(
            environment: environment,
            platformBridge: platformBridge
        )
        do {
            let result = try await endpoints.fetchSemesterProgressOverview(
                semesterId: semesterId,
                studentCode: studentCode
            )
            overview = result
            selectedSemesterID = result.selectedSemester?.id
            if !didSeedExpansion {
                didSeedExpansion = true
                let groups = result.groupedCourses()
                expandedCourseIDs = Set(groups.prefix(1).map(\.id))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
