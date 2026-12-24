import SwiftUI
import VAUCore
import VAUDesignSystem

public enum LMSHubTab: String, CaseIterable, Hashable, Sendable {
    case courses
    case tasks
    case grades
    case messages

    public func title(language: AppLanguage) -> String {
        switch self {
        case .courses: L10n.string("lms.tab_courses", language: language)
        case .tasks: L10n.string("lms.tab_tasks", language: language)
        case .grades: L10n.string("lms.tab_grades", language: language)
        case .messages: L10n.string("lms.tab_messages", language: language)
        }
    }
}

public struct LMSHubView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var feed: LMSFeed
    private let initialCourseIdentifier: String?
    private let language: AppLanguage
    private let onOpenURL: (URL) -> Void
    private let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var selectedTab: LMSHubTab = .courses
    @State private var selectedSemester: String?
    @State private var favouritesOnly = false
    @State private var searchQuery = ""
    @State private var taskFilter: LMSTaskFilter = .pending
    @State private var activeCourse: LMSCourse?
    @State private var activeAssignment: LMSAssignment?
    @State private var activeQuiz: LMSQuiz?
    @State private var activeConversation: LMSConversation?
    @State private var activeFilePreview: LMSFilePreviewTarget?
    @State private var activeReminderDeadline: LMSDeadlineItem?
    @State private var downloadingFileID: String?
    @State private var expandedGradeCourseIDs: Set<Int> = []
    @State private var didAutoDeepLink = false
    @State private var hasAppeared = false
    @State private var toasts = ToastQueue()
    @State private var hapticTick = 0

    private enum LMSTaskFilter: String, CaseIterable, Hashable {
        case pending
        case submittedOnTime
        case submittedLate
        case upcoming

        func label(_ language: AppLanguage) -> String {
            switch self {
            case .pending: language == .en ? "Pending" : "Chưa làm"
            case .submittedOnTime: L10n.string("lms.filter_submitted_on_time", language: language)
            case .submittedLate: L10n.string("lms.filter_submitted_late", language: language)
            case .upcoming: language == .en ? "Events" : "Sắp tới"
            }
        }
    }

    public init(
        feed: LMSFeed,
        initialCourseIdentifier: String? = nil,
        language: AppLanguage = .vi,
        onOpenURL: @escaping (URL) -> Void = { _ in },
        @ViewBuilder pdfContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    ) {
        self.feed = feed
        self.initialCourseIdentifier = initialCourseIdentifier
        self.language = language
        self.onOpenURL = onOpenURL
        self.pdfContent = pdfContent
    }

    private var isVI: Bool { language == .vi }

    private var filteredCourses: [LMSCourse] {
        guard let overview = feed.overview else { return [] }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return overview.courses.filter { course in
            if favouritesOnly && !course.isFavourite { return false }
            if let selectedSemester, course.semesterTag != selectedSemester { return false }
            if !needle.isEmpty {
                let hay = RoomCodeNormalizer.foldVietnameseDiacritics(
                    "\(course.cleanTitle) \(course.fullName) \(course.courseCode ?? "") \(course.facultyLabel ?? "")"
                ).lowercased()
                return hay.contains(needle)
            }
            return true
        }
    }

    public var body: some View {
        Group {
            if let deepLinked = activeCourse,
               initialCourseIdentifier != nil,
               didAutoDeepLink
            {
                LMSCourseDetailView(
                    feed: feed,
                    course: deepLinked,
                    language: language,
                    onOpenURL: onOpenURL,
                    pdfContent: pdfContent
                )
            } else {
                hubScrollBody
            }
        }
        .background(palette.canvas)
        .navigationTitle(activeCourse != nil && initialCourseIdentifier != nil && didAutoDeepLink
            ? (activeCourse?.cleanTitle ?? L10n.string("lms.title", language: language))
            : L10n.string("lms.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if let requestedTab = feed.requestedHubTab {
                selectedTab = requestedTab
                feed.requestedHubTab = nil
            }
            if let rawFilter = feed.requestedTaskFilterRaw,
               let parsed = LMSTaskFilter(rawValue: rawFilter)
            {
                taskFilter = parsed
                feed.requestedTaskFilterRaw = nil
            }
            let loaded = await feed.load(force: false)
            if !didAutoDeepLink, let target = initialCourseIdentifier, !target.isEmpty {
                if let matched = loaded?.courses.first(where: { $0.matches(identifier: target) }) {
                    activeCourse = matched
                    didAutoDeepLink = true
                }
            }
            withAnimation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)) {
                hasAppeared = true
            }
        }
        .navigationDestination(item: Binding(
            get: { (initialCourseIdentifier != nil && didAutoDeepLink) ? nil : activeCourse },
            set: { activeCourse = $0 }
        )) { course in
            LMSCourseDetailView(
                feed: feed,
                course: course,
                language: language,
                onOpenURL: onOpenURL,
                pdfContent: pdfContent
            )
        }
        .sheet(item: $activeAssignment) { assignment in
            NavigationStack {
                LMSAssignmentDetailSheet(
                    feed: feed,
                    course: feed.overview?.courses.first(where: { $0.id == assignment.courseID }),
                    assignment: assignment,
                    language: language,
                    pdfContent: pdfContent,
                    onOpenURL: onOpenURL,
                    onToast: { msg, fail in toasts.show(msg, failure: fail) }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeQuiz) { quiz in
            NavigationStack {
                LMSQuizDetailSheet(
                    feed: feed,
                    quiz: quiz,
                    language: language,
                    onToast: { msg, fail in toasts.show(msg, failure: fail) }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeConversation) { conversation in
            NavigationStack {
                LMSConversationDetailSheet(
                    feed: feed,
                    conversation: conversation,
                    language: language,
                    onOpenURL: onOpenURL,
                    onToast: { msg, fail in toasts.show(msg, failure: fail) }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeFilePreview) { target in
            NavigationStack {
                LMSFileViewerSheet(
                    title: target.title,
                    fileURL: target.fileURL,
                    isPDF: target.isPDF,
                    language: language,
                    pdfContent: pdfContent
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeReminderDeadline) { deadline in
            NavigationStack {
                LMSDeadlineReminderSheet(
                    item: deadline,
                    feed: feed,
                    language: language,
                    onSaved: { msg in toasts.show(msg, failure: false) }
                )
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .toastStack(toasts)
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var hubScrollBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(L10n.string("lms.title", language: language), symbol: "graduationcap")

                summaryStrip

                FlightSelector(LMSHubTab.allCases, value: $selectedTab) { tab in
                    tab.title(language: language)
                }

                contentBody
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            _ = await feed.load(force: true)
        }
    }

    private var summaryStrip: some View {
        let summary = feed.progressSummary
        let courseVal = summary.map { "\($0.totalCourses)" } ?? "--"
        let courseDetail = summary.flatMap { s in
            s.activeSemesterLabel.map { "\(s.activeCoursesCount) · \($0)" }
        }
        let progressVal = summary.map { "\($0.percentageInt)%" } ?? "--"
        let progressDetail = summary.map { "\($0.completedTasks)/\($0.totalTasks)" }
        let pendingVal = summary.map { "\($0.pendingTasks)" } ?? "--"
        let pendingDetail = summary.flatMap { s in
            s.upcomingEventsCountText(isVI: isVI)
        }

        return MetricStrip(
            items: [
                MetricTileItem(
                    id: "lms-courses",
                    label: isVI ? "Khóa học" : "Courses",
                    value: courseVal,
                    detail: courseDetail,
                    tone: .blue
                ),
                MetricTileItem(
                    id: "lms-progress",
                    label: isVI ? "Tiến độ" : "Progress",
                    value: progressVal,
                    detail: progressDetail,
                    tone: (summary?.overallFraction ?? 0) >= 0.7 ? .success : .blue
                ),
                MetricTileItem(
                    id: "lms-pending",
                    label: isVI ? "Chưa xong" : "Pending",
                    value: pendingVal,
                    detail: pendingDetail,
                    tone: (summary?.pendingTasks ?? 0) > 0 ? .copper : .neutral
                ),
            ]
        )
    }

    @ViewBuilder
    private var contentBody: some View {
        if feed.isLoading && feed.overview == nil {
            loadingSkeleton
        } else if let err = feed.errorMessage, feed.overview == nil {
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: err,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { _ = await feed.load(force: true) }
            }
        } else if let overview = feed.overview {
            switch selectedTab {
            case .courses:
                coursesTabBody(overview)
            case .tasks:
                tasksTabBody(overview)
            case .grades:
                gradesTabBody(overview)
            case .messages:
                messagesTabBody(overview)
            }
        } else {
            loadingSkeleton
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        VAUSkeletonBlock(width: 190, height: 18)
                        VAUSkeletonBlock(width: 120, height: 14)
                        VAUSkeletonBlock(height: 6)
                    }
                }
            }
        }
    }

    // MARK: - Courses Tab

    private func coursesTabBody(_ overview: LMSDashboardOverview) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            // Search bar
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.tertiaryInk)
                TextField(
                    isVI ? "Tìm môn học, mã học phần..." : "Search course or code...",
                    text: $searchQuery
                )
                .vauTextStyle(.callout)
                .foregroundStyle(palette.primaryInk)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, VAUSpacing.sm)
            .padding(.vertical, 10)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))

            // Semester & Favourite filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    filterChip(
                        title: isVI ? "Tất cả (\(overview.courses.count))" : "All (\(overview.courses.count))",
                        selected: selectedSemester == nil && !favouritesOnly
                    ) {
                        selectedSemester = nil
                        favouritesOnly = false
                    }

                    ForEach(overview.semesterTags, id: \.self) { tag in
                        filterChip(
                            title: tag,
                            selected: selectedSemester == tag && !favouritesOnly
                        ) {
                            favouritesOnly = false
                            selectedSemester = (selectedSemester == tag) ? nil : tag
                        }
                    }

                    filterChip(
                        title: isVI ? "Yêu thích" : "Starred",
                        symbol: "star.fill",
                        selected: favouritesOnly
                    ) {
                        favouritesOnly.toggle()
                        if favouritesOnly { selectedSemester = nil }
                    }
                }
            }

            if !overview.recentItems.isEmpty && searchQuery.isEmpty && selectedSemester == nil && !favouritesOnly {
                recentStrip(overview)
            }

            if filteredCourses.isEmpty {
                VAUEmptyStateView(
                    systemImage: "graduationcap",
                    title: isVI ? "Không tìm thấy khóa học" : "No Matching Courses",
                    message: isVI ? "Thử đổi bộ lọc học kỳ hoặc từ khóa tìm kiếm." : "Try clearing your filter or search query."
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(filteredCourses.enumerated()), id: \.element.id) { idx, course in
                        LMSCourseCard(
                            course: course,
                            language: language,
                            animateProgress: hasAppeared,
                            onSelect: {
                                hapticTick += 1
                                activeCourse = course
                            },
                            onToggleFavourite: {
                                hapticTick += 1
                                Task {
                                    do {
                                        try await feed.toggleFavourite(course: course)
                                    } catch {
                                        toasts.show(error.localizedDescription, failure: true)
                                    }
                                }
                            }
                        )
                        .vauEntrance(visible: hasAppeared, index: idx)
                    }
                }
            }
        }
    }

    private func recentStrip(_ overview: LMSDashboardOverview) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(isVI ? "Truy cập gần đây" : "Recently Accessed")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    ForEach(overview.recentItems.prefix(6)) { item in
                        Button {
                            hapticTick += 1
                            if let course = overview.courses.first(where: { $0.id == item.courseID }) {
                                activeCourse = course
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 5) {
                                    Image(systemName: LMSCourseModule(id: item.cmid, instance: 0, modName: item.modName, name: item.name).symbolName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.accentBlue)
                                    Text(item.name)
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.primaryInk)
                                        .lineLimit(1)
                                }
                                Text(LMSCourse(id: item.courseID, shortName: item.courseName, fullName: item.courseName).cleanTitle)
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(width: 210, alignment: .leading)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
            }
        }
    }

    // MARK: - Tasks & Timeline Tab

    private func tasksTabBody(_ overview: LMSDashboardOverview) -> some View {
        let pendingAssignments = overview.assignments
            .filter { !$0.isSubmitted }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        let pendingQuizzes = overview.quizzes
            .filter { !$0.isFinished }
            .sorted { ($0.timeClose ?? .distantFuture) < ($1.timeClose ?? .distantFuture) }
        let submittedOnTimeAssignments = overview.assignments
            .filter(\.isSubmittedOnTimeOrEarly)
            .sorted { ($0.submittedAt ?? $0.dueDate ?? .distantPast) > ($1.submittedAt ?? $1.dueDate ?? .distantPast) }
        let submittedLateAssignments = overview.assignments
            .filter(\.isSubmittedLate)
            .sorted { ($0.submittedAt ?? $0.dueDate ?? .distantPast) > ($1.submittedAt ?? $1.dueDate ?? .distantPast) }
        let doneQuizzes = overview.quizzes.filter(\.isFinished)

        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    ForEach(LMSTaskFilter.allCases, id: \.self) { filter in
                        let count: Int = switch filter {
                        case .pending: pendingAssignments.count + pendingQuizzes.count
                        case .submittedOnTime: submittedOnTimeAssignments.count + doneQuizzes.count
                        case .submittedLate: submittedLateAssignments.count
                        case .upcoming: overview.upcomingEvents.count
                        }
                        filterChip(
                            title: "\(filter.label(language)) (\(count))",
                            symbol: filter == .submittedLate && count > 0 ? "clock.badge.exclamationmark" : nil,
                            selected: taskFilter == filter
                        ) {
                            taskFilter = filter
                        }
                    }
                }
            }

            switch taskFilter {
            case .pending:
                if pendingAssignments.isEmpty && pendingQuizzes.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "checkmark.seal",
                        title: isVI ? "Không còn bài tồn đọng" : "All Caught Up",
                        message: isVI ? "Bạn đã hoàn thành toàn bộ bài tập và trắc nghiệm hiện có." : "All assignments and quizzes are completed."
                    )
                } else {
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(pendingAssignments) { assign in
                            assignmentRowCard(assign)
                        }
                        ForEach(pendingQuizzes) { quiz in
                            quizRowCard(quiz)
                        }
                    }
                }

            case .submittedOnTime:
                if submittedOnTimeAssignments.isEmpty && doneQuizzes.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "tray",
                        title: isVI ? "Chưa có bài đã nộp đúng hạn" : "No On-Time Submissions"
                    )
                } else {
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(submittedOnTimeAssignments) { assign in
                            assignmentRowCard(assign)
                        }
                        ForEach(doneQuizzes) { quiz in
                            quizRowCard(quiz)
                        }
                    }
                }

            case .submittedLate:
                if submittedLateAssignments.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "checkmark.circle",
                        title: isVI ? "Không có bài nộp trễ" : "No Late Submissions",
                        message: isVI ? "Mọi bài đã nộp của bạn đều hoàn thành sớm hoặc đúng hạn." : "All your submitted work was turned in on time."
                    )
                } else {
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(submittedLateAssignments) { assign in
                            assignmentRowCard(assign)
                        }
                    }
                }

            case .upcoming:
                if overview.upcomingEvents.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "calendar",
                        title: isVI ? "Không có sự kiện sắp tới" : "No Upcoming Events"
                    )
                } else {
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(overview.upcomingEvents) { event in
                            calendarEventCard(event, overview: overview)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Grades Tab

    private func gradesTabBody(_ overview: LMSDashboardOverview) -> some View {
        let gradeMap = Dictionary(uniqueKeysWithValues: overview.courseGrades.map { ($0.courseID, $0) })

        return LazyVStack(spacing: VAUSpacing.xs) {
            ForEach(overview.courses) { course in
                let summary = gradeMap[course.id]
                let isExpanded = expandedGradeCourseIDs.contains(course.id)
                let cachedItems = feed.courseDetails[course.id]?.gradeItems

                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        Button {
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                if isExpanded {
                                    expandedGradeCourseIDs.remove(course.id)
                                } else {
                                    expandedGradeCourseIDs.insert(course.id)
                                }
                            }
                            if !isExpanded && cachedItems == nil {
                                Task { _ = try? await feed.loadCourseDetail(for: course) }
                            }
                        } label: {
                            HStack(spacing: VAUSpacing.sm) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(course.cleanTitle)
                                        .vauTextStyle(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.primaryInk)
                                        .multilineTextAlignment(.leading)
                                    if let tag = course.semesterTag {
                                        Text(tag)
                                            .vauTextStyle(.timestamp)
                                            .foregroundStyle(palette.secondaryInk)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text(summary?.gradeFormatted ?? "-")
                                    .vauTextStyle(.metricCompact)
                                    .foregroundStyle(
                                        (summary?.rawGrade ?? 0) > 0 ? palette.success : palette.secondaryInk
                                    )

                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.tertiaryInk)
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            }
                            .padding(VAUSpacing.md)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if isExpanded {
                            ObsidianDivider()
                            if let items = cachedItems {
                                if items.isEmpty {
                                    Text(isVI ? "Chưa có cột điểm thành phần." : "No grade items yet.")
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                        .padding(VAUSpacing.md)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    VStack(spacing: 0) {
                                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                            if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                            HStack(spacing: VAUSpacing.sm) {
                                                Text(item.name)
                                                    .vauTextStyle(item.isCourseTotal ? .footnoteMedium : .footnote)
                                                    .foregroundStyle(item.isCourseTotal ? palette.accentBlue : palette.primaryInk)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                Text(item.gradeFormatted)
                                                    .vauTextStyle(.code)
                                                    .foregroundStyle(item.gradeRaw != nil ? palette.primaryInk : palette.tertiaryInk)
                                            }
                                            .padding(.horizontal, VAUSpacing.md)
                                            .padding(.vertical, 10)
                                        }
                                    }
                                }
                            } else {
                                HStack {
                                    ProgressView().controlSize(.small)
                                    Text(isVI ? "Đang tải sổ điểm..." : "Loading gradebook...")
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                }
                                .padding(VAUSpacing.md)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Messages & Notifications Tab

    private func messagesTabBody(_ overview: LMSDashboardOverview) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            if !overview.conversations.isEmpty {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    SectionHeader(isVI ? "Tin nhắn" : "Messages")
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(overview.conversations) { conv in
                            Button {
                                hapticTick += 1
                                activeConversation = conv
                            } label: {
                                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                                        Image(systemName: "person.circle.fill")
                                            .font(.system(size: 30))
                                            .foregroundStyle(palette.accentBlue)

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack {
                                                Text(conv.peerName)
                                                    .vauTextStyle(.subheadline)
                                                    .fontWeight(.semibold)
                                                    .foregroundStyle(palette.primaryInk)
                                                Spacer()
                                                if let dt = conv.lastMessageAt {
                                                    Text(formatShortDate(dt))
                                                        .vauTextStyle(.timestamp)
                                                        .foregroundStyle(palette.tertiaryInk)
                                                }
                                            }
                                            if let snippet = conv.lastMessageHTML {
                                                Text(LMSHTMLFormatter.plainText(from: snippet))
                                                    .vauTextStyle(.footnote)
                                                    .foregroundStyle(palette.secondaryInk)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
            }

            if !overview.notifications.isEmpty {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    SectionHeader(isVI ? "Thông báo LMS" : "LMS Notifications")
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(overview.notifications) { notif in
                            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(notif.subject)
                                            .vauTextStyle(.subheadline)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(palette.primaryInk)
                                        Spacer()
                                        if !notif.isRead {
                                            Circle().fill(palette.accentBlue).frame(width: 7, height: 7)
                                        }
                                    }
                                    if !notif.smallMessage.isEmpty {
                                        Text(LMSHTMLFormatter.plainText(from: notif.smallMessage))
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.secondaryInk)
                                            .lineLimit(3)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if overview.conversations.isEmpty && overview.notifications.isEmpty {
                VAUEmptyStateView(
                    systemImage: "bubble.left.and.bubble.right",
                    title: isVI ? "Chưa có tin nhắn hay thông báo" : "No Messages or Notifications"
                )
            }
        }
    }

    // MARK: - Row Builders

    private func filterChip(title: String, symbol: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            hapticTick += 1
            action()
        } label: {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.caption2)
                }
                Text(title)
                    .vauTextStyle(.footnoteMedium)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? palette.onAccent : palette.primaryInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(selected ? palette.accentBlue : palette.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func assignmentRowCard(_ assign: LMSAssignment) -> some View {
        let category = assign.category()
        let tone: StatusPillTone = switch category {
        case .submittedOnTime: assign.isGraded ? .success : .blue
        case .submittedLate: .warning
        case .draft: .blue
        case .overdue: .danger
        case .pending: .copper
        }

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: VAUSpacing.xs) {
                    Button {
                        hapticTick += 1
                        activeAssignment = assign
                    } label: {
                        HStack(alignment: .top, spacing: VAUSpacing.xs) {
                            Image(systemName: assign.isSubmittedLate ? "clock.badge.exclamationmark" : "doc.badge.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(tone.foreground(in: palette))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(assign.name)
                                    .vauTextStyle(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(palette.primaryInk)
                                    .multilineTextAlignment(.leading)
                                Text(assign.courseName)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .trailing, spacing: 6) {
                        StatusPill(category.label(language: language), tone: tone, compact: true)
                        if !assign.isSubmitted, let due = assign.dueDate {
                            LMSReminderBellButton(
                                config: feed.reminderConfig(for: assign.deadlineID),
                                language: language
                            ) {
                                hapticTick += 1
                                activeReminderDeadline = LMSDeadlineItem(
                                    id: assign.deadlineID,
                                    kind: .assignment,
                                    courseID: assign.courseID,
                                    courseName: assign.courseName,
                                    title: assign.name,
                                    dueDate: due,
                                    cutoffDate: assign.cutoffDate,
                                    assignmentID: assign.id,
                                    cmid: assign.cmid
                                )
                            }
                        }
                    }
                }

                HStack(spacing: VAUSpacing.sm) {
                    if let timing = assign.submissionTimingText(language: language) {
                        Label(
                            timing,
                            systemImage: assign.isSubmittedLate ? "exclamationmark.triangle" : "checkmark.circle"
                        )
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(assign.isSubmittedLate ? palette.warning : palette.success)
                    } else if let due = assign.dueDate {
                        Label(
                            (isVI ? "Hạn: " : "Due: ") + formatShortDate(due),
                            systemImage: "clock"
                        )
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(assign.isOverdue() ? palette.danger : palette.secondaryInk)
                    } else {
                        Text(isVI ? "Không giới hạn hạn nộp" : "No due date")
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    Spacer()
                    if let grade = assign.gradeDisplay, !grade.isEmpty {
                        Text(LMSHTMLFormatter.plainText(from: grade))
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.success)
                    }
                }

                if !assign.submittedFiles.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(assign.submittedFiles) { file in
                                Button {
                                    hapticTick += 1
                                    Task { await openSubmittedFile(file) }
                                } label: {
                                    HStack(spacing: 5) {
                                        if downloadingFileID == file.id {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Image(systemName: file.symbolName)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(palette.accentBlue)
                                        }
                                        Text(file.fileName)
                                            .vauTextStyle(.timestamp)
                                            .foregroundStyle(palette.primaryInk)
                                            .lineLimit(1)
                                        if let sz = file.formattedSize {
                                            Text("· \(sz)")
                                                .vauTextStyle(.timestamp)
                                                .foregroundStyle(palette.tertiaryInk)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(palette.elevatedSurface, in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)
                            }
                        }
                    }
                }
            }
        }
    }

    private func quizRowCard(_ quiz: LMSQuiz) -> some View {
        let tone: StatusPillTone = quiz.isFinished ? .success : .copper
        let badge = quiz.isFinished
            ? (isVI ? "Đã làm" : "Finished")
            : (isVI ? "Chưa làm" : "Pending")

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: VAUSpacing.xs) {
                    Button {
                        hapticTick += 1
                        activeQuiz = quiz
                    } label: {
                        HStack(alignment: .top, spacing: VAUSpacing.xs) {
                            Image(systemName: "checklist")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(tone.foreground(in: palette))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(quiz.name)
                                    .vauTextStyle(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(palette.primaryInk)
                                    .multilineTextAlignment(.leading)
                                Text(quiz.courseName)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .trailing, spacing: 6) {
                        StatusPill(badge, tone: tone, compact: true)
                        if !quiz.isFinished, let close = quiz.timeClose {
                            LMSReminderBellButton(
                                config: feed.reminderConfig(for: "quiz-\(quiz.id)"),
                                language: language
                            ) {
                                hapticTick += 1
                                activeReminderDeadline = LMSDeadlineItem(
                                    id: "quiz-\(quiz.id)",
                                    kind: .quiz,
                                    courseID: quiz.courseID,
                                    courseName: quiz.courseName,
                                    title: quiz.name,
                                    dueDate: close,
                                    quizID: quiz.id,
                                    cmid: quiz.cmid
                                )
                            }
                        }
                    }
                }

                HStack(spacing: VAUSpacing.sm) {
                    if quiz.timeLimitSeconds > 0 {
                        Label("\(quiz.timeLimitSeconds / 60) phút", systemImage: "timer")
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    if let close = quiz.timeClose {
                        Text((isVI ? "Đóng: " : "Closes: ") + formatShortDate(close))
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    Spacer()
                    if let best = quiz.bestGrade {
                        Text(String(format: "%.1f/%.0f", best, quiz.maxGrade))
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.success)
                    }
                }
            }
        }
    }

    private func calendarEventCard(_ event: LMSCalendarEvent, overview: LMSDashboardOverview) -> some View {
        let cleanCourse = event.courseName.map { LMSCourse(id: 0, shortName: $0, fullName: $0).cleanTitle }
        let deadlineID = "event-\(event.id)"
        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                Button {
                    hapticTick += 1
                    if let cid = event.courseID,
                       let course = overview.courses.first(where: { $0.id == cid })
                    {
                        activeCourse = course
                    }
                } label: {
                    HStack(alignment: .center, spacing: VAUSpacing.sm) {
                        Image(systemName: event.moduleName == "attendance" ? "checkmark.circle.fill" : "calendar.badge.clock")
                            .font(.title3)
                            .foregroundStyle(event.isOverdue ? palette.danger : palette.accentBlue)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.name)
                                .vauTextStyle(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                            if let cleanCourse {
                                Text(cleanCourse)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }
                            Text(formatShortDate(event.startDate))
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentCopper)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if event.startDate > Date() {
                    LMSReminderBellButton(
                        config: feed.reminderConfig(for: deadlineID),
                        language: language
                    ) {
                        hapticTick += 1
                        let kind: LMSDeadlineKind = switch (event.moduleName ?? "").lowercased() {
                        case "assign": .assignment
                        case "quiz": .quiz
                        case "forum": .forum
                        case "attendance": .attendance
                        default: .other
                        }
                        activeReminderDeadline = LMSDeadlineItem(
                            id: deadlineID,
                            kind: kind,
                            courseID: event.courseID,
                            courseName: cleanCourse ?? "",
                            title: event.name,
                            dueDate: event.startDate
                        )
                    }
                }
            }
        }
    }

    private func openSubmittedFile(_ file: LMSFileItem) async {
        downloadingFileID = file.id
        defer { downloadingFileID = nil }
        do {
            let localURL = try await feed.downloadFile(file)
            activeFilePreview = LMSFilePreviewTarget(
                id: file.id,
                title: file.fileName,
                fileURL: localURL,
                isPDF: file.isPDF
            )
        } catch {
            toasts.show(error.localizedDescription, failure: true)
        }
    }

    private func formatShortDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: isVI ? "vi_VN" : "en_US")
        df.dateFormat = "HH:mm · dd/MM/yyyy"
        return df.string(from: date)
    }
}

private extension LMSProgressSummary {
    func upcomingEventsCountText(isVI: Bool) -> String? {
        if overdueTasks > 0 {
            return isVI ? "\(overdueTasks) quá hạn" : "\(overdueTasks) overdue"
        }
        if nextEvent != nil {
            return isVI ? "Có lịch mới" : "Event soon"
        }
        return nil
    }
}

private struct LMSCourseCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let course: LMSCourse
    let language: AppLanguage
    let animateProgress: Bool
    let onSelect: () -> Void
    let onToggleFavourite: () -> Void

    private var isVI: Bool { language == .vi }

    var body: some View {
        let progress = course.progressFraction
        let pct = Int((progress * 100).rounded())

        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    Button(action: onSelect) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if let term = course.semesterTag {
                                    Text(term)
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.accentBlue)
                                }
                                if let cls = course.classSectionTag {
                                    Text("· \(cls)")
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                        .lineLimit(1)
                                }
                            }

                            Text(course.cleanTitle)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            if let code = course.courseCode {
                                Text(code)
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button(action: onToggleFavourite) {
                        Image(systemName: course.isFavourite ? "star.fill" : "star")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(course.isFavourite ? palette.accentCopper : palette.tertiaryInk)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }

                if course.totalAssessments > 0 || course.hasTrackableProgress {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.elevatedSurface)
                            Capsule()
                                .fill(progress >= 1.0 ? palette.success : palette.accentBlue)
                                .frame(width: max(progress > 0 ? 8 : 0, proxy.size.width * (animateProgress ? progress : 0)))
                                .animation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion), value: animateProgress)
                        }
                    }
                    .frame(height: 5)
                    .padding(.top, 2)
                }

                Button(action: onSelect) {
                    HStack(spacing: VAUSpacing.sm) {
                        if course.totalAssessments > 0 {
                            Label(
                                isVI
                                    ? "\(course.completedAssessments)/\(course.totalAssessments) bài (\(pct)%)"
                                    : "\(course.completedAssessments)/\(course.totalAssessments) done (\(pct)%)",
                                systemImage: course.pendingAssessments == 0 ? "checkmark.circle.fill" : "doc.text"
                            )
                            .vauTextStyle(.footnote)
                            .foregroundStyle(course.pendingAssessments == 0 ? palette.success : palette.secondaryInk)
                        } else {
                            Text(course.facultyLabel ?? (isVI ? "Mở tài liệu & bài giảng" : "Open course materials"))
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        if let grade = course.gradeText, !grade.isEmpty, grade != "-" {
                            StatusPill(grade, tone: .success, compact: true)
                        }

                        VAUIcon.disclosure
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct LMSConversationDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let feed: LMSFeed
    let conversation: LMSConversation
    let language: AppLanguage
    let onOpenURL: (URL) -> Void
    let onToast: (String, Bool) -> Void

    @State private var messages: [LMSMessageItem] = []
    @State private var isLoading = true
    @State private var draft = ""
    @State private var isSending = false

    private var isVI: Bool { language == .vi }

    var body: some View {
        VStack(spacing: 0) {
            if isLoading && messages.isEmpty {
                Spacer()
                ProgressView()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: VAUSpacing.sm) {
                        ForEach(messages) { msg in
                            let isMine = msg.senderID == feed.userID
                            let plain = LMSHTMLFormatter.plainText(from: msg.textHTML)
                            let links = LMSHTMLFormatter.extractLinks(from: msg.textHTML)

                            VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                                Text(plain)
                                    .vauTextStyle(.callout)
                                    .foregroundStyle(isMine ? palette.onAccent : palette.primaryInk)
                                    .textSelection(.enabled)

                                ForEach(links, id: \.url) { link in
                                    Button {
                                        onOpenURL(link.url)
                                    } label: {
                                        Label(link.label, systemImage: "arrow.up.right.square")
                                            .vauTextStyle(.footnoteMedium)
                                            .foregroundStyle(isMine ? palette.onAccent : palette.accentBlue)
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(
                                isMine ? palette.accentBlue : palette.surface,
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
                        }
                    }
                    .padding(VAUSpacing.md)
                }
            }

            ObsidianDivider()

            HStack(spacing: VAUSpacing.xs) {
                TextField(isVI ? "Nhập tin nhắn..." : "Type a message...", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .vauTextStyle(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Button {
                    Task { await send() }
                } label: {
                    if isSending {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? palette.tertiaryInk : palette.accentBlue)
                    }
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
            .background(palette.surface)
        }
        .background(palette.canvas)
        .navigationTitle(conversation.peerName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
        }
        .task {
            messages = conversation.messages.reversed()
            if let fresh = try? await feed.loadConversationMessages(conversationID: conversation.id), !fresh.isEmpty {
                messages = fresh
            }
            await feed.markConversationRead(conversationID: conversation.id)
            isLoading = false
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            if let sent = try await feed.sendMessage(conversationID: conversation.id, text: text) {
                messages.append(sent)
            }
            draft = ""
        } catch {
            onToast(error.localizedDescription, true)
        }
    }
}
