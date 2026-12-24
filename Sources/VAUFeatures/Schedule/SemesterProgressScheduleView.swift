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
            case .weeklyGrid: return isVI ? "Lưới tuần" : "Week Grid"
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
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                headerRow

                if let ov = overview {
                    semesterControlBar(ov)
                    telemetryStrip(ov)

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
        .scrollIndicators(.hidden)
        .refreshable {
            await load(semesterId: selectedSemesterID)
        }
        .task {
            if overview == nil {
                await load(semesterId: nil)
            }
        }
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: displayMode)
    }

    // MARK: - Header & Controls

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            FlightHeading(
                isVI ? "Lịch học toàn kỳ" : "Semester Schedule",
                route: .semesterProgressSchedule
            )
            Spacer(minLength: 4)
            if let onOpenCourseRegistration {
                Button(action: onOpenCourseRegistration) {
                    Label(isVI ? "ĐKHP" : "Register", systemImage: "checklist.unchecked")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(palette.accentBlue.opacity(palette.isDark ? 0.16 : 0.12), in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
            }
        }
    }

    private func semesterControlBar(_ ov: SemesterProgressOverview) -> some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(ov.semesters.reversed()) { sem in
                    Button {
                        guard sem.id != ov.selectedSemester?.id else { return }
                        selectedSemesterID = sem.id
                        didSeedExpansion = false
                        Task { await load(semesterId: sem.id) }
                    } label: {
                        HStack {
                            Text(sem.isActive ? "\(sem.name) ★" : sem.name)
                            if sem.id == ov.selectedSemester?.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentBlue)
                    Text(ov.selectedSemester?.name ?? (isVI ? "Chọn học kỳ" : "Semester"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                    if ov.selectedSemester?.isActive == true {
                        Circle().fill(palette.success).frame(width: 6, height: 6)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryInk)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.surface, in: Capsule())
                .overlay(Capsule().stroke(palette.hairline, lineWidth: 0.75))
            }

            Spacer(minLength: 4)

            if isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    private func telemetryStrip(_ ov: SemesterProgressOverview) -> some View {
        HStack(spacing: 8) {
            metricTile(
                value: "\(ov.totalCourseCount)",
                label: isVI ? "Học phần" : "Courses",
                tint: palette.accentBlue
            )
            metricTile(
                value: "\(ov.totalCredits)",
                label: isVI ? "Tín chỉ" : "Credits",
                tint: palette.success
            )
            metricTile(
                value: "\(ov.classBlocks.count)",
                label: isVI ? "Khung lịch" : "Blocks",
                tint: palette.primaryInk
            )
            metricTile(
                value: "\(ov.examBlocks.count)",
                label: isVI ? "Lịch thi" : "Exams",
                tint: palette.accentCopper
            )
        }
    }

    private func metricTile(value: String, label: String, tint: Color) -> some View {
        ObsidianCard(padding: 10, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(value)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(tint)
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
        HStack(spacing: 3) {
            ForEach(DisplayMode.allCases, id: \.self) { mode in
                let active = displayMode == mode
                Button {
                    displayMode = mode
                } label: {
                    Text(mode.title(language: language))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if active {
                                Capsule().fill(palette.primaryInk)
                                    .matchedGeometryEffect(id: "sem-prog-mode", in: modeNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.surface, in: Capsule())
    }

    // MARK: - By Course Accordion Section

    private func coursesSection(_ ov: SemesterProgressOverview) -> some View {
        let allGroups = ov.groupedCourses()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups = query.isEmpty ? allGroups : allGroups.filter { g in
            g.subjectName.lowercased().contains(query)
                || g.courseSectionCode.lowercased().contains(query)
                || (g.lecturerDisplay?.lowercased().contains(query) ?? false)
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
                    Text(allExpanded ? (isVI ? "Thu gọn" : "Collapse") : (isVI ? "Mở hết" : "Expand"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(palette.surface, in: Capsule())
                }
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
                ForEach(groups) { group in
                    courseGroupCard(group)
                }
            }
        }
    }

    private func courseGroupCard(_ group: SemesterCourseProgressGroup) -> some View {
        let isExpanded = expandedCourseIDs.contains(group.id)
        let isUnscheduled = group.classBlocks.isEmpty

        return ObsidianCard(padding: 0, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : VAUAnimation.snappy) {
                        if isExpanded {
                            expandedCourseIDs.remove(group.id)
                        } else {
                            expandedCourseIDs.insert(group.id)
                        }
                    }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(group.courseSectionCode)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(palette.accentBlue)
                                Text("· \(group.credits) TC")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(palette.secondaryInk)
                                if isUnscheduled {
                                    StatusPill(group.sectionType.badgeLabel(language: language), tone: .warning)
                                } else if !group.examBlocks.isEmpty {
                                    StatusPill("\(group.examBlocks.count) \(isVI ? "ca thi" : "exam")", tone: .copper)
                                }
                            }
                            Text(group.subjectName)
                                .font(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)

                            HStack(spacing: 8) {
                                if let lecturer = group.lecturerDisplay, !lecturer.isEmpty {
                                    Label(lecturer, systemImage: "person")
                                }
                                if let start = group.progressStartDate, !start.isEmpty {
                                    let end = group.progressEndDate ?? start
                                    Label(
                                        "\(CourseRegistrationWeeklyGrid.formatShortDate(start)) – \(CourseRegistrationWeeklyGrid.formatShortDate(end))",
                                        systemImage: "calendar"
                                    )
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 6) {
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(palette.secondaryInk)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            if group.meetingCount > 0 {
                                Text("\(group.meetingCount) \(isVI ? "buổi" : "mtgs")")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                        }
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    ObsidianDivider()
                    VStack(alignment: .leading, spacing: 8) {
                        if group.classBlocks.isEmpty && group.examBlocks.isEmpty {
                            Text(
                                isVI
                                    ? "Lớp học phần này chưa có khung lịch chi tiết trên hệ thống."
                                    : "No detailed schedule slots published yet for this course section."
                            )
                            .font(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .padding(.vertical, 4)
                        } else {
                            ForEach(group.classBlocks) { block in
                                scheduleBlockRow(block)
                            }
                            ForEach(group.examBlocks) { exam in
                                scheduleBlockRow(exam)
                            }
                        }

                        // Quick actions: LMS + Room map
                        HStack(spacing: 12) {
                            if group.courseSectionId > 0 {
                                Button {
                                    onOpenLMS("\(group.courseSectionId)")
                                } label: {
                                    Label("VAU LMS", systemImage: "graduationcap.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.accentBlue)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(palette.accentBlue.opacity(palette.isDark ? 0.16 : 0.12), in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)
                            }

                            if let room = group.classBlocks.compactMap(\.displayRoomCode).first(where: { !$0.localizedCaseInsensitiveContains("online") }) {
                                Button {
                                    onFocusRoom(room)
                                } label: {
                                    Label(room, systemImage: "mappin.and.ellipse")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.primaryInk)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(palette.elevatedSurface, in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)
                            }
                        }
                        .padding(.top, 2)
                    }
                    .padding(14)
                }
            }
        }
    }

    private func scheduleBlockRow(_ block: SemesterScheduleBlock) -> some View {
        let tint: Color = switch block.visualKind {
        case .theory: palette.accentBlue
        case .practice: palette.success
        case .online: .cyan
        case .exam: block.isCancelledExam ? palette.danger : palette.accentCopper
        case .other: palette.secondaryInk
        }

        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 2) {
                Text(CourseScheduleConflict.shortDayLabel(block.dayOfWeek, language: language))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Text(block.periodRangeLabel)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
            }
            .frame(width: 68)
            .padding(.vertical, 6)
            .background(tint.opacity(palette.isDark ? 0.14 : 0.10), in: .rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(block.isClassSchedule ? block.visualKind.label(language: language) : (block.examTypeName ?? (isVI ? "Lịch thi" : "Exam")))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(tint)
                    if block.isCancelledExam {
                        StatusPill(isVI ? "Đã hủy" : "Cancelled", tone: .danger)
                    }
                    if block.isSkillBasedExam, let skill = block.examSkillName, !skill.isEmpty {
                        StatusPill(skill, tone: .blue)
                    }
                    Spacer(minLength: 2)
                    if let room = block.displayRoomCode ?? block.roomName, !room.isEmpty {
                        Button {
                            if !room.localizedCaseInsensitiveContains("online") {
                                onFocusRoom(room)
                            }
                        } label: {
                            Text(room)
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundStyle(palette.primaryInk)
                        }
                        .buttonStyle(.plain)
                    }
                }

                let startFmt = CourseRegistrationWeeklyGrid.formatShortDate(block.startDate)
                let endFmt = CourseRegistrationWeeklyGrid.formatShortDate(block.endDate)
                Text(startFmt == endFmt ? startFmt : "\(startFmt) – \(endFmt)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)

                if let note = block.note, !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(palette.elevatedSurface.opacity(0.65), in: .rect(cornerRadius: 12))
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
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(palette.tertiaryInk)
            TextField(
                isVI ? "Tìm môn học, mã lớp, phòng, giảng viên..." : "Search course, room, lecturer...",
                text: $searchText
            )
            .font(.subheadline)
            .foregroundStyle(palette.primaryInk)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.surface, in: .rect(cornerRadius: 12))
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
                expandedCourseIDs = Set(groups.prefix(2).map(\.id))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
