import SwiftUI
import UniformTypeIdentifiers
import VAUCore
import VAUDesignSystem
#if canImport(PhotosUI) && os(iOS)
import PhotosUI
#endif

private enum LMSCourseTab: String, CaseIterable, Hashable {
    case content
    case assessments
    case grades
    case info

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .content: language == .en ? "Content" : "Nội dung"
        case .assessments: language == .en ? "Tasks" : "Bài tập"
        case .grades: language == .en ? "Grades" : "Điểm"
        case .info: language == .en ? "People" : "Lớp học"
        }
    }
}

struct LMSFilePreviewTarget: Identifiable {
    let id: String
    let title: String
    let fileURL: URL
    let isPDF: Bool
}

public struct LMSCourseDetailView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let feed: LMSFeed
    let course: LMSCourse
    let language: AppLanguage
    let onOpenURL: (URL) -> Void
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var detail: LMSCourseDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selectedTab: LMSCourseTab = .content
    @State private var expandedSections: Set<Int> = []
    @State private var downloadingFileID: String?
    @State private var activeFilePreview: LMSFilePreviewTarget?
    @State private var activeReminderDeadline: LMSDeadlineItem?
    @State private var activePage: LMSPageItem?
    @State private var activeAssignment: LMSAssignment?
    @State private var activeQuiz: LMSQuiz?
    @State private var activeForum: LMSForum?
    @State private var activeAttendanceCMID: Int?
    @State private var toasts = ToastQueue()
    @State private var hapticTick = 0

    private var isVI: Bool { language == .vi }
    private var resolvedCourse: LMSCourse { detail?.course ?? course }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                courseHeroCard

                FlightSelector(LMSCourseTab.allCases, value: $selectedTab) { tab in
                    tab.title(language)
                }

                if isLoading && detail == nil {
                    loadingPlaceholder
                } else if let errorMessage, detail == nil {
                    VAUErrorRetryView(
                        title: L10n.string("common.error", language: language),
                        message: errorMessage,
                        retryTitle: L10n.string("common.retry", language: language)
                    ) {
                        Task { await loadDetail(force: true) }
                    }
                } else if let detail {
                    switch selectedTab {
                    case .content:
                        sectionsTab(detail)
                    case .assessments:
                        assessmentsTab(detail)
                    case .grades:
                        gradesTab(detail)
                    case .info:
                        infoTab(detail)
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .navigationTitle(resolvedCourse.cleanTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    hapticTick += 1
                    Task {
                        do {
                            try await feed.toggleFavourite(course: resolvedCourse)
                            if let updated = feed.courseDetails[course.id] {
                                detail = updated
                            }
                        } catch {
                            toasts.show(error.localizedDescription, failure: true)
                        }
                    }
                } label: {
                    Image(systemName: resolvedCourse.isFavourite ? "star.fill" : "star")
                        .foregroundStyle(resolvedCourse.isFavourite ? palette.accentCopper : palette.secondaryInk)
                }
            }
        }
        .refreshable {
            await loadDetail(force: true)
        }
        .task(id: course.id) {
            await loadDetail(force: false)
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
        .sheet(item: $activePage) { page in
            NavigationStack {
                LMSPageReaderSheet(page: page, language: language, onOpenURL: onOpenURL)
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeAssignment) { assignment in
            NavigationStack {
                LMSAssignmentDetailSheet(
                    feed: feed,
                    course: resolvedCourse,
                    assignment: assignment,
                    language: language,
                    pdfContent: pdfContent,
                    onOpenURL: onOpenURL,
                    onToast: { msg, fail in
                        toasts.show(msg, failure: fail)
                        Task { await loadDetail(force: true) }
                    }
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
                    onToast: { msg, fail in
                        toasts.show(msg, failure: fail)
                        Task { await loadDetail(force: true) }
                    }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeForum) { forum in
            NavigationStack {
                LMSForumSheet(
                    feed: feed,
                    forum: forum,
                    language: language,
                    onOpenURL: onOpenURL,
                    onToast: { msg, fail in toasts.show(msg, failure: fail) }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: Binding(
            get: { activeAttendanceCMID.map { IdentifiableInt(value: $0) } },
            set: { activeAttendanceCMID = $0?.value }
        )) { wrapped in
            NavigationStack {
                LMSAttendanceSheet(
                    feed: feed,
                    cmid: wrapped.value,
                    courseTitle: resolvedCourse.cleanTitle,
                    language: language,
                    onOpenURL: onOpenURL
                )
            }
            .presentationDragIndicator(.visible)
        }
        .toastStack(toasts)
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var courseHeroCard: some View {
        let c = resolvedCourse
        let pct = Int((c.progressFraction * 100).rounded())
        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    if let term = c.semesterTag {
                        StatusPill(term, tone: .blue, compact: true)
                    }
                    if let code = c.courseCode {
                        Text(code)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    Spacer()
                    if let grade = c.gradeText, !grade.isEmpty, grade != "-" {
                        StatusPill(grade, tone: .success, compact: true)
                    }
                }

                Text(c.cleanTitle)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                if let teachers = detail?.teachers, !teachers.isEmpty {
                    Label(
                        teachers.map(\.fullName).joined(separator: ", "),
                        systemImage: "person.badge.shield.checkmark"
                    )
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                }

                if c.totalAssessments > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(isVI ? "Tiến độ bài tập & kiểm tra" : "Assessment Progress")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            Spacer()
                            Text("\(c.completedAssessments)/\(c.totalAssessments) (\(pct)%)")
                                .vauTextStyle(.code)
                                .foregroundStyle(c.pendingAssessments == 0 ? palette.success : palette.accentBlue)
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.elevatedSurface)
                                Capsule()
                                    .fill(c.pendingAssessments == 0 ? palette.success : palette.accentBlue)
                                    .frame(width: max(c.progressFraction > 0 ? 8 : 0, proxy.size.width * c.progressFraction))
                            }
                        }
                        .frame(height: 6)
                    }
                }
            }
        }
    }

    private var loadingPlaceholder: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 170, height: 16)
                        VAUSkeletonBlock(height: 14)
                        VAUSkeletonBlock(width: 210, height: 14)
                    }
                }
            }
        }
    }

    // MARK: - Sections Tab

    private func sectionsTab(_ detail: LMSCourseDetail) -> some View {
        let nonEmpty = detail.sections.filter { !$0.modules.isEmpty || !LMSHTMLFormatter.plainText(from: $0.summaryHTML).isEmpty }
        return LazyVStack(spacing: VAUSpacing.sm) {
            ForEach(nonEmpty) { section in
                let isExpanded = expandedSections.contains(section.id)
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        Button {
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                if isExpanded {
                                    expandedSections.remove(section.id)
                                } else {
                                    expandedSections.insert(section.id)
                                }
                            }
                        } label: {
                            HStack(spacing: VAUSpacing.sm) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(section.name)
                                        .vauTextStyle(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.primaryInk)
                                        .multilineTextAlignment(.leading)
                                    Text("\(section.modules.count) " + (isVI ? "mục" : "items"))
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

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
                            VStack(spacing: 0) {
                                let summaryText = LMSHTMLFormatter.plainText(from: section.summaryHTML)
                                if !summaryText.isEmpty {
                                    Text(summaryText)
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(VAUSpacing.md)
                                    ObsidianDivider(inset: VAUSpacing.md)
                                }
                                ForEach(Array(section.modules.enumerated()), id: \.element.id) { idx, mod in
                                    if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                    moduleRow(mod, detail: detail)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func moduleRow(_ mod: LMSCourseModule, detail: LMSCourseDetail) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack(alignment: .top, spacing: VAUSpacing.sm) {
                Button {
                    handleModuleTap(mod, detail: detail)
                } label: {
                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                        Image(systemName: mod.symbolName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.accentBlue)
                            .frame(width: 24, height: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(mod.name)
                                .vauTextStyle(.callout)
                                .fontWeight(.medium)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)

                            Text(mod.typeLabel(language: language))
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)

                            if mod.modName == "label", let desc = mod.descriptionHTML {
                                let plain = LMSHTMLFormatter.plainText(from: desc)
                                if !plain.isEmpty && plain != mod.name {
                                    Text(plain)
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                        .padding(.top, 2)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if mod.isManuallyCompletable {
                    Button {
                        hapticTick += 1
                        Task {
                            do {
                                self.detail = try await feed.toggleCompletion(
                                    course: resolvedCourse,
                                    cmid: mod.id,
                                    completed: !mod.isCompleted
                                )
                            } catch {
                                toasts.show(error.localizedDescription, failure: true)
                            }
                        }
                    } label: {
                        Image(systemName: mod.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(mod.isCompleted ? palette.success : palette.tertiaryInk)
                    }
                    .buttonStyle(.plain)
                } else if mod.modName != "label" && mod.files.isEmpty {
                    VAUIcon.disclosure.padding(.top, 4)
                }
            }

            // Inline files for resources & folders
            if !mod.files.isEmpty {
                VStack(spacing: 6) {
                    ForEach(mod.files) { file in
                        Button {
                            hapticTick += 1
                            Task { await openFile(file) }
                        } label: {
                            HStack(spacing: VAUSpacing.xs) {
                                Image(systemName: file.symbolName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(file.isPDF ? palette.accentCopper : palette.accentBlue)
                                Text(file.fileName)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.primaryInk)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 4)
                                if downloadingFileID == file.id {
                                    ProgressView().controlSize(.mini)
                                } else if let sz = file.formattedSize {
                                    Text(sz)
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(downloadingFileID != nil)
                    }
                }
                .padding(.leading, 32)
            }
        }
        .padding(.horizontal, VAUSpacing.md)
        .padding(.vertical, 11)
    }

    // MARK: - Assessments Tab

    private func assessmentsTab(_ detail: LMSCourseDetail) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            if detail.assignments.isEmpty && detail.quizzes.isEmpty {
                VAUEmptyStateView(
                    systemImage: "checklist",
                    title: isVI ? "Chưa có bài tập hay kiểm tra" : "No Assignments or Quizzes"
                )
            } else {
                if !detail.assignments.isEmpty {
                    SectionHeader(isVI ? "Bài tập (\(detail.assignments.count))" : "Assignments (\(detail.assignments.count))")
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(detail.assignments) { assign in
                            let category = assign.category()
                            let tone: StatusPillTone = switch category {
                            case .submittedOnTime: .success
                            case .submittedLate: .warning
                            case .draft: .blue
                            case .overdue: .danger
                            case .pending: .copper
                            }
                            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                                        Button {
                                            hapticTick += 1
                                            activeAssignment = assign
                                        } label: {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(assign.name)
                                                    .vauTextStyle(.subheadline)
                                                    .fontWeight(.semibold)
                                                    .foregroundStyle(palette.primaryInk)
                                                    .multilineTextAlignment(.leading)
                                                if let due = assign.dueDate {
                                                    Text((isVI ? "Hạn: " : "Due: ") + due.formatted(date: .abbreviated, time: .shortened))
                                                        .vauTextStyle(.timestamp)
                                                        .foregroundStyle(assign.isOverdue() ? palette.danger : palette.secondaryInk)
                                                }
                                                if let timing = assign.submissionTimingText(language: language) {
                                                    Text(timing)
                                                        .vauTextStyle(.timestamp)
                                                        .foregroundStyle(assign.isSubmittedLate ? palette.warning : palette.success)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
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
                                                        courseName: resolvedCourse.cleanTitle,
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

                                    if !assign.submittedFiles.isEmpty {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 6) {
                                                ForEach(assign.submittedFiles) { file in
                                                    Button {
                                                        hapticTick += 1
                                                        Task { await openFile(file) }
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
                                                        }
                                                        .padding(.horizontal, 9)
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
                    }
                }

                if !detail.quizzes.isEmpty {
                    SectionHeader(isVI ? "Trắc nghiệm (\(detail.quizzes.count))" : "Quizzes (\(detail.quizzes.count))")
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(detail.quizzes) { quiz in
                            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                HStack(spacing: VAUSpacing.sm) {
                                    Button {
                                        hapticTick += 1
                                        activeQuiz = quiz
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(quiz.name)
                                                .vauTextStyle(.subheadline)
                                                .fontWeight(.semibold)
                                                .foregroundStyle(palette.primaryInk)
                                                .multilineTextAlignment(.leading)
                                            if let close = quiz.timeClose {
                                                Text((isVI ? "Đóng: " : "Closes: ") + close.formatted(date: .abbreviated, time: .shortened))
                                                    .vauTextStyle(.timestamp)
                                                    .foregroundStyle(palette.secondaryInk)
                                            } else if quiz.timeLimitSeconds > 0 {
                                                Text("\(quiz.timeLimitSeconds / 60) " + (isVI ? "phút" : "min"))
                                                    .vauTextStyle(.timestamp)
                                                    .foregroundStyle(palette.secondaryInk)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    VStack(alignment: .trailing, spacing: 6) {
                                        StatusPill(
                                            quiz.isFinished ? (isVI ? "Đã làm" : "Done") : (isVI ? "Chưa làm" : "Pending"),
                                            tone: quiz.isFinished ? .success : .copper,
                                            compact: true
                                        )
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
                                                    courseName: resolvedCourse.cleanTitle,
                                                    title: quiz.name,
                                                    dueDate: close,
                                                    quizID: quiz.id,
                                                    cmid: quiz.cmid
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Grades Tab

    private func gradesTab(_ detail: LMSCourseDetail) -> some View {
        if detail.gradeItems.isEmpty {
            return AnyView(
                VAUEmptyStateView(
                    systemImage: "chart.bar",
                    title: isVI ? "Chưa có điểm trên LMS" : "No LMS Grades Yet"
                )
            )
        }
        return AnyView(
            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    ForEach(Array(detail.gradeItems.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                        HStack(alignment: .center, spacing: VAUSpacing.sm) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .vauTextStyle(item.isCourseTotal ? .subheadline : .callout)
                                    .fontWeight(item.isCourseTotal ? .bold : .regular)
                                    .foregroundStyle(item.isCourseTotal ? palette.accentBlue : palette.primaryInk)
                                if let pct = item.percentageFormatted, pct != "-", !pct.isEmpty {
                                    Text(pct)
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.secondaryInk)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(item.gradeFormatted)
                                .vauTextStyle(.codeLarge)
                                .foregroundStyle(item.gradeRaw != nil ? palette.success : palette.tertiaryInk)
                        }
                        .padding(VAUSpacing.md)
                    }
                }
            }
        )
    }

    // MARK: - Info & People Tab

    private func infoTab(_ detail: LMSCourseDetail) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            if !detail.teachers.isEmpty {
                SectionHeader(isVI ? "Giảng viên phụ trách" : "Instructors")
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(detail.teachers.enumerated()), id: \.element.id) { idx, teacher in
                            if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                            HStack(spacing: VAUSpacing.sm) {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(palette.accentBlue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(teacher.fullName)
                                        .vauTextStyle(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.primaryInk)
                                    if let email = teacher.email, !email.isEmpty {
                                        Text(email)
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.secondaryInk)
                                    }
                                }
                                Spacer()
                            }
                            .padding(VAUSpacing.md)
                        }
                    }
                }
            }

            if !detail.forums.isEmpty {
                SectionHeader(isVI ? "Diễn đàn & Thông báo" : "Forums")
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(detail.forums.enumerated()), id: \.element.id) { idx, forum in
                            if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                            Button {
                                hapticTick += 1
                                activeForum = forum
                            } label: {
                                HStack {
                                    Image(systemName: "bubble.left.and.bubble.right")
                                        .foregroundStyle(palette.accentBlue)
                                    Text(forum.name)
                                        .vauTextStyle(.callout)
                                        .foregroundStyle(palette.primaryInk)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Text("\(forum.discussionCount)")
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.secondaryInk)
                                    VAUIcon.disclosure
                                }
                                .padding(VAUSpacing.md)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                HStack {
                    Label(isVI ? "Tổng số thành viên lớp" : "Total Enrolled", systemImage: "person.3")
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                    Spacer()
                    Text("\(detail.participantCount)")
                        .vauTextStyle(.codeLarge)
                        .foregroundStyle(palette.primaryInk)
                }
            }
        }
    }

    // MARK: - Actions

    private func loadDetail(force: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            let loaded = try await feed.loadCourseDetail(for: course, force: force)
            detail = loaded
            if expandedSections.isEmpty {
                for sec in loaded.sections.prefix(2) where !sec.modules.isEmpty {
                    expandedSections.insert(sec.id)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func handleModuleTap(_ mod: LMSCourseModule, detail: LMSCourseDetail) {
        hapticTick += 1
        switch mod.modName {
        case "assign":
            if let found = detail.assignments.first(where: { $0.cmid == mod.id || $0.id == mod.instance }) {
                activeAssignment = found
            }
        case "quiz":
            if let found = detail.quizzes.first(where: { $0.cmid == mod.id || $0.id == mod.instance }) {
                activeQuiz = found
            }
        case "forum":
            if let found = detail.forums.first(where: { $0.cmid == mod.id || $0.id == mod.instance }) {
                activeForum = found
            }
        case "page":
            if let found = detail.pages.first(where: { $0.cmid == mod.id || $0.id == mod.instance }) {
                activePage = found
            }
        case "attendance":
            activeAttendanceCMID = mod.id
        case "url", "msteams", "bigbluebuttonbn":
            if let target = mod.externalURL ?? mod.webURL {
                onOpenURL(target)
            }
        case "resource":
            if let first = mod.files.first {
                Task { await openFile(first) }
            }
        default:
            if let first = mod.files.first {
                Task { await openFile(first) }
            } else if let url = mod.externalURL ?? mod.webURL {
                onOpenURL(url)
            }
        }
    }

    private func openFile(_ file: LMSFileItem) async {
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
}

// MARK: - Assignment Submission Sheet

struct LMSAssignmentDetailSheet<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let feed: LMSFeed
    let course: LMSCourse?
    let assignment: LMSAssignment
    let language: AppLanguage
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    let onOpenURL: (URL) -> Void
    let onToast: (String, Bool) -> Void

    @State private var onlineText = ""
    @State private var stagedFiles: [(id: UUID, data: Data, fileName: String, mimeType: String)] = []
    @State private var showsFileImporter = false
    @State private var isSubmitting = false
    @State private var showsConfirmSubmit = false
    @State private var activePreview: LMSFilePreviewTarget?
    @State private var activeReminder: LMSDeadlineItem?
    @State private var downloadingID: String?
    #if canImport(PhotosUI) && os(iOS)
    @State private var photoItems: [PhotosPickerItem] = []
    #endif

    private var isVI: Bool { language == .vi }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        let category = assignment.category()
                        let tone: StatusPillTone = switch category {
                        case .submittedOnTime: .success
                        case .submittedLate: .warning
                        case .draft: .blue
                        case .overdue: .danger
                        case .pending: .copper
                        }

                        HStack {
                            Text(assignment.courseName)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                            Spacer()
                            StatusPill(
                                category.label(language: language),
                                tone: tone,
                                compact: true
                            )
                        }

                        Text(assignment.name)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)

                        if let due = assignment.dueDate {
                            HStack(spacing: 8) {
                                Label(
                                    (isVI ? "Hạn nộp: " : "Due: ") + due.formatted(date: .abbreviated, time: .shortened),
                                    systemImage: "clock"
                                )
                                .vauTextStyle(.footnote)
                                .foregroundStyle(assignment.isOverdue() ? palette.danger : palette.secondaryInk)

                                Spacer(minLength: 4)

                                if !assignment.isSubmitted {
                                    LMSReminderBellButton(
                                        config: feed.reminderConfig(for: assignment.deadlineID),
                                        language: language,
                                        compact: false
                                    ) {
                                        activeReminder = LMSDeadlineItem(
                                            id: assignment.deadlineID,
                                            kind: .assignment,
                                            courseID: assignment.courseID,
                                            courseName: course?.cleanTitle ?? assignment.courseName,
                                            title: assignment.name,
                                            dueDate: due,
                                            cutoffDate: assignment.cutoffDate,
                                            assignmentID: assignment.id,
                                            cmid: assignment.cmid
                                        )
                                    }
                                }
                            }
                        }

                        if let timing = assignment.submissionTimingText(language: language) {
                            Label(
                                timing,
                                systemImage: assignment.isSubmittedLate ? "exclamationmark.triangle" : "checkmark.circle"
                            )
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(assignment.isSubmittedLate ? palette.warning : palette.success)
                        }

                        if let grade = assignment.gradeDisplay, !grade.isEmpty {
                            ObsidianDivider()
                            HStack {
                                Text(isVI ? "Điểm đánh giá" : "Grade")
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.secondaryInk)
                                Spacer()
                                Text(LMSHTMLFormatter.plainText(from: grade))
                                    .vauTextStyle(.codeLarge)
                                    .foregroundStyle(palette.success)
                            }
                        }
                    }
                }

                let introText = LMSHTMLFormatter.plainText(from: assignment.introHTML)
                if !introText.isEmpty || !assignment.introAttachments.isEmpty {
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            Text(isVI ? "Đề bài & hướng dẫn" : "Instructions")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            if !introText.isEmpty {
                                Text(introText)
                                    .vauTextStyle(.callout)
                                    .foregroundStyle(palette.primaryInk)
                                    .textSelection(.enabled)
                            }
                            ForEach(assignment.introAttachments) { file in
                                fileRowButton(file)
                            }
                        }
                    }
                }

                if !assignment.submittedFiles.isEmpty || !(assignment.submittedOnlineText ?? "").isEmpty {
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            Text(isVI ? "Bài đã nộp" : "Your Submission")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.success)
                            if let txt = assignment.submittedOnlineText, !txt.isEmpty {
                                Text(LMSHTMLFormatter.plainText(from: txt))
                                    .vauTextStyle(.callout)
                                    .foregroundStyle(palette.primaryInk)
                            }
                            ForEach(assignment.submittedFiles) { file in
                                fileRowButton(file)
                            }
                        }
                    }
                }

                if let fb = assignment.feedbackHTML {
                    let fbText = LMSHTMLFormatter.plainText(from: fb)
                    if !fbText.isEmpty {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(isVI ? "Nhận xét của giảng viên" : "Instructor Feedback")
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.accentBlue)
                                Text(fbText)
                                    .vauTextStyle(.callout)
                                    .foregroundStyle(palette.primaryInk)
                            }
                        }
                    }
                }

                if assignment.canEdit || assignment.canSubmit {
                    submissionComposer
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(isVI ? "Chi tiết bài tập" : "Assignment")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
        }
        .fileImporter(
            isPresented: $showsFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handlePickedFiles(result)
        }
        #if canImport(PhotosUI) && os(iOS)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await handlePickedPhotos(items)
                photoItems = []
            }
        }
        #endif
        .sheet(item: $activePreview) { target in
            NavigationStack {
                LMSFileViewerSheet(
                    title: target.title,
                    fileURL: target.fileURL,
                    isPDF: target.isPDF,
                    language: language,
                    pdfContent: pdfContent
                )
            }
        }
        .sheet(item: $activeReminder) { deadline in
            NavigationStack {
                LMSDeadlineReminderSheet(
                    item: deadline,
                    feed: feed,
                    language: language,
                    onSaved: { msg in onToast(msg, false) }
                )
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            isVI ? "Xác nhận nộp bài?" : "Submit Assignment?",
            isPresented: $showsConfirmSubmit,
            titleVisibility: .visible
        ) {
            Button(isVI ? "Nộp bài ngay" : "Submit Now") {
                Task { await submit(finalize: true) }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        }
        .onAppear {
            if onlineText.isEmpty, let existing = assignment.submittedOnlineText {
                onlineText = LMSHTMLFormatter.plainText(from: existing)
            }
        }
    }

    private var submissionComposer: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Text(isVI ? "Nộp bài trực tiếp" : "Submit Work")
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)

                if assignment.allowOnlineText {
                    TextEditor(text: $onlineText)
                        .scrollContentBackground(.hidden)
                        .vauTextStyle(.callout)
                        .frame(minHeight: 84)
                        .padding(8)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if assignment.allowFileSubmission {
                    HStack(spacing: VAUSpacing.xs) {
                        Button {
                            showsFileImporter = true
                        } label: {
                            Label(isVI ? "Chọn tệp" : "Add File", systemImage: "doc.badge.plus")
                                .font(VAUType.footnoteMedium)
                                .foregroundStyle(palette.primaryInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        #if canImport(PhotosUI) && os(iOS)
                        PhotosPicker(selection: $photoItems, maxSelectionCount: max(1, assignment.maxFiles), matching: .images) {
                            Label(isVI ? "Chọn ảnh" : "Photos", systemImage: "photo.on.rectangle")
                                .font(VAUType.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        }
                        #endif
                    }

                    ForEach(stagedFiles, id: \.id) { file in
                        HStack {
                            Image(systemName: "paperclip").foregroundStyle(palette.accentBlue)
                            Text(file.fileName).vauTextStyle(.footnote).lineLimit(1)
                            Spacer()
                            Button {
                                stagedFiles.removeAll { $0.id == file.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(palette.tertiaryInk)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                let hasContent = !stagedFiles.isEmpty || !onlineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(spacing: VAUSpacing.xs) {
                    Button {
                        Task { await submit(finalize: false) }
                    } label: {
                        Text(isVI ? "Lưu nháp" : "Save Draft")
                            .vauTextStyle(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(palette.primaryInk)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(!hasContent || isSubmitting)

                    Button {
                        showsConfirmSubmit = true
                    } label: {
                        HStack(spacing: 6) {
                            if isSubmitting { ProgressView().controlSize(.small).tint(palette.onAccent) }
                            Text(isVI ? "Nộp bài" : "Submit")
                                .vauTextStyle(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(hasContent ? palette.accentBlue : palette.accentBlue.opacity(0.4), in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(!hasContent || isSubmitting)
                }
            }
        }
    }

    private func fileRowButton(_ file: LMSFileItem) -> some View {
        Button {
            Task {
                downloadingID = file.id
                defer { downloadingID = nil }
                do {
                    let url = try await feed.downloadFile(file)
                    activePreview = LMSFilePreviewTarget(id: file.id, title: file.fileName, fileURL: url, isPDF: file.isPDF)
                } catch {
                    onToast(error.localizedDescription, true)
                }
            }
        } label: {
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: file.symbolName).foregroundStyle(palette.accentBlue)
                Text(file.fileName).vauTextStyle(.footnote).foregroundStyle(palette.primaryInk).lineLimit(1)
                Spacer()
                if downloadingID == file.id {
                    ProgressView().controlSize(.mini)
                } else if let sz = file.formattedSize {
                    Text(sz).vauTextStyle(.timestamp).foregroundStyle(palette.tertiaryInk)
                }
            }
            .padding(10)
            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.obsidianPressable)
    }

    private func submit(finalize: Bool) async {
        isSubmitting = true
        defer { isSubmitting = false }
        let trimmedText = onlineText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await feed.saveAndOptionallySubmitAssignment(
                course: course,
                assignID: assignment.id,
                onlineText: assignment.allowOnlineText ? trimmedText : nil,
                files: stagedFiles.map { ($0.data, $0.fileName, $0.mimeType) },
                submitForGrading: finalize && assignment.canSubmit
            )
            onToast(isVI ? (finalize ? "Đã nộp bài thành công" : "Đã lưu bản nháp bài nộp") : "Submission saved", false)
            dismiss()
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func handlePickedFiles(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else { return }
        for url in urls {
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                stagedFiles.append((UUID(), data, url.lastPathComponent, lmsMimeType(for: url)))
            }
        }
    }

    #if canImport(PhotosUI) && os(iOS)
    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        for (idx, item) in items.enumerated() {
            if let data = try? await item.loadTransferable(type: Data.self) {
                stagedFiles.append((UUID(), data, "bai-nop-\(Int(Date().timeIntervalSince1970))-\(idx + 1).jpg", "image/jpeg"))
            }
        }
    }
    #endif
}

// MARK: - Quiz Detail & Live Attempt Runner

struct LMSQuizDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let feed: LMSFeed
    let quiz: LMSQuiz
    let language: AppLanguage
    let onToast: (String, Bool) -> Void

    @State private var detail: LMSQuiz
    @State private var isLoading = false
    @State private var reviewMessage: String?
    @State private var reviewQuestions: [LMSQuizQuestionSlot] = []
    @State private var activeAttempt: LMSQuizAttempt?
    @State private var attemptQuestions: [LMSQuizQuestionSlot] = []
    @State private var selectedAnswers: [String: String] = [:]
    @State private var isStarting = false
    @State private var isSubmittingAttempt = false
    @State private var showsFinishConfirm = false
    @State private var activeReminder: LMSDeadlineItem?

    private var isVI: Bool { language == .vi }

    init(feed: LMSFeed, quiz: LMSQuiz, language: AppLanguage, onToast: @escaping (String, Bool) -> Void) {
        self.feed = feed
        self.quiz = quiz
        self.language = language
        self.onToast = onToast
        self._detail = State(initialValue: quiz)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                if let attempt = activeAttempt {
                    liveAttemptRunner(attempt)
                } else {
                    quizOverview
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(detail.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
        }
        .task {
            isLoading = true
            if let refreshed = try? await feed.loadQuizDetail(quiz) {
                detail = refreshed
            }
            isLoading = false
        }
        .confirmationDialog(
            isVI ? "Nộp bài trắc nghiệm?" : "Submit Quiz Attempt?",
            isPresented: $showsFinishConfirm,
            titleVisibility: .visible
        ) {
            Button(isVI ? "Nộp bài" : "Submit") {
                Task { await finishAttempt() }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        }
    }

    private var quizOverview: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    Text(detail.courseName)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)
                    Text(detail.name)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)

                    HStack(spacing: VAUSpacing.md) {
                        if detail.timeLimitSeconds > 0 {
                            Label("\(detail.timeLimitSeconds / 60) phút", systemImage: "timer")
                        }
                        if detail.maxAttempts > 0 {
                            Label("\(detail.attempts.count)/\(detail.maxAttempts) lượt", systemImage: "repeat")
                        }
                        Label(String(format: "Thang %.0f", detail.maxGrade), systemImage: "star")
                    }
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)

                    if let open = detail.timeOpen {
                        Text((isVI ? "Mở: " : "Opens: ") + open.formatted(date: .abbreviated, time: .shortened))
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    if let close = detail.timeClose {
                        HStack {
                            Text((isVI ? "Đóng: " : "Closes: ") + close.formatted(date: .abbreviated, time: .shortened))
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                            Spacer()
                            if !detail.isFinished {
                                LMSReminderBellButton(
                                    config: feed.reminderConfig(for: "quiz-\(detail.id)"),
                                    language: language,
                                    compact: false
                                ) {
                                    activeReminder = LMSDeadlineItem(
                                        id: "quiz-\(detail.id)",
                                        kind: .quiz,
                                        courseID: detail.courseID,
                                        courseName: detail.courseName,
                                        title: detail.name,
                                        dueDate: close,
                                        quizID: detail.id,
                                        cmid: detail.cmid
                                    )
                                }
                            }
                        }
                    }
                }
            }
            .sheet(item: $activeReminder) { deadline in
                NavigationStack {
                    LMSDeadlineReminderSheet(
                        item: deadline,
                        feed: feed,
                        language: language,
                        onSaved: { msg in onToast(msg, false) }
                    )
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }

            if !detail.preventReasons.isEmpty {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(detail.preventReasons, id: \.self) { reason in
                            Label(LMSHTMLFormatter.plainText(from: reason), systemImage: "lock.fill")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.accentCopper)
                        }
                    }
                }
            } else if detail.canAttempt || detail.inProgressAttempt != nil {
                Button {
                    Task { await startOrResumeAttempt() }
                } label: {
                    HStack {
                        if isStarting { ProgressView().controlSize(.small).tint(palette.onAccent) }
                        Text(
                            detail.inProgressAttempt != nil
                                ? (isVI ? "Tiếp tục làm bài" : "Resume Attempt")
                                : (isVI ? "Bắt đầu làm bài" : "Start Quiz")
                        )
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                    }
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isStarting)
            }

            if !detail.attempts.isEmpty {
                SectionHeader(isVI ? "Lịch sử làm bài" : "Attempt History")
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(detail.attempts.enumerated()), id: \.element.id) { idx, att in
                            if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                            Button {
                                Task { await loadReview(attemptID: att.id) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text((isVI ? "Lượt " : "Attempt ") + "\(att.attemptNumber)")
                                            .vauTextStyle(.subheadline)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(palette.primaryInk)
                                        if let fin = att.timeFinish {
                                            Text(fin.formatted(date: .abbreviated, time: .shortened))
                                                .vauTextStyle(.timestamp)
                                                .foregroundStyle(palette.secondaryInk)
                                        }
                                    }
                                    Spacer()
                                    if let grade = att.sumGrades {
                                        Text(String(format: "%.2f", grade))
                                            .vauTextStyle(.codeLarge)
                                            .foregroundStyle(palette.success)
                                    } else {
                                        StatusPill(att.isFinished ? (isVI ? "Hoàn thành" : "Finished") : att.state, tone: .success, compact: true)
                                    }
                                }
                                .padding(VAUSpacing.md)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let reviewMessage {
                Text(reviewMessage)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .padding(VAUSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
            }

            if !reviewQuestions.isEmpty {
                SectionHeader(isVI ? "Xem lại câu hỏi" : "Review")
                ForEach(reviewQuestions) { q in
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        Text(LMSHTMLFormatter.plainText(from: q.html))
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.primaryInk)
                    }
                }
            }
        }
    }

    private func liveAttemptRunner(_ attempt: LMSQuizAttempt) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            ForEach(attemptQuestions) { q in
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        Text((isVI ? "Câu " : "Question ") + "\(q.slot)")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentBlue)
                        Text(LMSHTMLFormatter.plainText(from: q.html))
                            .vauTextStyle(.callout)
                            .foregroundStyle(palette.primaryInk)

                        if !q.choices.isEmpty {
                            ForEach(q.choices) { choice in
                                let isChosen = selectedAnswers[choice.name] == choice.value
                                Button {
                                    selectedAnswers[choice.name] = choice.value
                                } label: {
                                    HStack(spacing: VAUSpacing.sm) {
                                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isChosen ? palette.accentBlue : palette.tertiaryInk)
                                        Text(choice.label)
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.primaryInk)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                    }
                                    .padding(10)
                                    .background(isChosen ? palette.subtleBlueFill : palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        } else if let field = q.answerFieldName {
                            TextField(
                                isVI ? "Nhập câu trả lời..." : "Enter answer...",
                                text: Binding(
                                    get: { selectedAnswers[field] ?? "" },
                                    set: { selectedAnswers[field] = $0 }
                                )
                            )
                            .vauTextStyle(.callout)
                            .padding(10)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }

            Button {
                showsFinishConfirm = true
            } label: {
                HStack {
                    if isSubmittingAttempt { ProgressView().controlSize(.small).tint(palette.onAccent) }
                    Text(isVI ? "Nộp bài trắc nghiệm" : "Submit Quiz")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
            }
            .buttonStyle(.obsidianPressable)
            .disabled(isSubmittingAttempt)
        }
    }

    private func startOrResumeAttempt() async {
        isStarting = true
        defer { isStarting = false }
        do {
            let att: LMSQuizAttempt
            if let existing = detail.inProgressAttempt {
                att = existing
            } else {
                att = try await feed.endpoints.startQuizAttempt(quizID: detail.id)
            }
            var allQuestions: [LMSQuizQuestionSlot] = []
            var page = 0
            while page >= 0 && page < 40 {
                let res = try await feed.endpoints.fetchQuizAttemptData(attemptID: att.id, page: page)
                allQuestions.append(contentsOf: res.questions)
                page = res.nextPage
            }
            attemptQuestions = allQuestions
            for q in allQuestions {
                for c in q.choices where c.isSelected {
                    selectedAnswers[c.name] = c.value
                }
            }
            activeAttempt = att
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func finishAttempt() async {
        guard let att = activeAttempt else { return }
        isSubmittingAttempt = true
        defer { isSubmittingAttempt = false }
        var pairs: [(String, String)] = []
        for q in attemptQuestions {
            if let seqName = q.sequenceCheckName, let seqVal = q.sequenceCheckValue {
                pairs.append((seqName, seqVal))
            }
        }
        for (k, v) in selectedAnswers {
            pairs.append((k, v))
        }
        do {
            _ = try await feed.endpoints.processQuizAttempt(attemptID: att.id, answers: pairs, finish: true)
            activeAttempt = nil
            if let refreshed = try? await feed.loadQuizDetail(detail) {
                detail = refreshed
            }
            onToast(isVI ? "Đã nộp bài trắc nghiệm" : "Quiz submitted", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func loadReview(attemptID: Int) async {
        reviewMessage = nil
        do {
            let res = try await feed.endpoints.fetchQuizAttemptReview(attemptID: attemptID)
            reviewQuestions = res.questions
            if res.questions.isEmpty {
                reviewMessage = isVI ? "Không có chi tiết xem lại cho lượt làm này." : "No review details available."
            }
        } catch {
            reviewMessage = error.localizedDescription
        }
    }
}

// MARK: - Forum Sheet, Attendance Sheet, Page Reader & File Viewer

private struct LMSForumSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let feed: LMSFeed
    let forum: LMSForum
    let language: AppLanguage
    let onOpenURL: (URL) -> Void
    let onToast: (String, Bool) -> Void

    @State private var discussions: [LMSForumDiscussion] = []
    @State private var isLoading = true
    @State private var selectedDiscussion: LMSForumDiscussion?
    @State private var posts: [LMSForumPost] = []
    @State private var showsComposer = false
    @State private var newSubject = ""
    @State private var newMessage = ""
    @State private var replyText = ""
    @State private var isSubmitting = false

    private var isVI: Bool { language == .vi }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                if let discussion = selectedDiscussion {
                    Button {
                        selectedDiscussion = nil
                        posts = []
                    } label: {
                        Label(isVI ? "Tất cả chủ đề" : "All Discussions", systemImage: "chevron.left")
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.accentBlue)
                    }
                    .buttonStyle(.plain)

                    ForEach(posts) { post in
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(post.subject)
                                    .vauTextStyle(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(palette.primaryInk)
                                Text(post.authorName)
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.accentBlue)
                                Text(LMSHTMLFormatter.plainText(from: post.messageHTML))
                                    .vauTextStyle(.callout)
                                    .foregroundStyle(palette.primaryInk)
                            }
                        }
                    }

                    if let rootPost = posts.first, rootPost.canReply {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                TextField(isVI ? "Viết phản hồi..." : "Write a reply...", text: $replyText, axis: .vertical)
                                    .lineLimit(2...5)
                                    .vauTextStyle(.callout)
                                Button {
                                    Task { await sendReply(to: rootPost, discussion: discussion) }
                                } label: {
                                    Text(isVI ? "Gửi phản hồi" : "Reply")
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.onAccent)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(palette.accentBlue, in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)
                                .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                            }
                        }
                    }
                } else if isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 40)
                } else if discussions.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "bubble.left.and.bubble.right",
                        title: isVI ? "Chưa có bài viết nào" : "No Discussions Yet"
                    )
                } else {
                    ForEach(discussions) { d in
                        Button {
                            Task {
                                selectedDiscussion = d
                                posts = (try? await feed.loadDiscussionPosts(discussionID: d.discussionID)) ?? []
                            }
                        } label: {
                            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(d.name)
                                        .vauTextStyle(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.primaryInk)
                                    HStack {
                                        Text(d.authorName).vauTextStyle(.timestamp).foregroundStyle(palette.accentBlue)
                                        Spacer()
                                        Text("\(d.replyCount) " + (isVI ? "phản hồi" : "replies"))
                                            .vauTextStyle(.timestamp)
                                            .foregroundStyle(palette.tertiaryInk)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
            }
            .padding(VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(forum.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
            if forum.type != "news" && selectedDiscussion == nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsComposer = true } label: { Image(systemName: "square.and.pencil") }
                }
            }
        }
        .sheet(isPresented: $showsComposer) {
            NavigationStack {
                Form {
                    TextField(isVI ? "Tiêu đề chủ đề" : "Subject", text: $newSubject)
                    TextEditor(text: $newMessage).frame(minHeight: 120)
                }
                .navigationTitle(isVI ? "Tạo chủ đề mới" : "New Discussion")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.string("common.cancel", language: language)) { showsComposer = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isVI ? "Đăng" : "Post") {
                            Task { await createTopic() }
                        }
                        .disabled(newSubject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                    }
                }
            }
        }
        .task {
            discussions = (try? await feed.loadForumDiscussions(forumID: forum.id)) ?? []
            isLoading = false
        }
    }

    private func createTopic() async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await feed.createDiscussion(forumID: forum.id, subject: newSubject, message: newMessage)
            newSubject = ""
            newMessage = ""
            showsComposer = false
            discussions = (try? await feed.loadForumDiscussions(forumID: forum.id)) ?? discussions
            onToast(isVI ? "Đã đăng chủ đề mới" : "Discussion posted", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func sendReply(to post: LMSForumPost, discussion: LMSForumDiscussion) async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await feed.replyForumPost(postID: post.id, subject: "Re: \(post.subject)", message: replyText)
            replyText = ""
            posts = (try? await feed.loadDiscussionPosts(discussionID: discussion.discussionID)) ?? posts
            onToast(isVI ? "Đã gửi phản hồi" : "Reply posted", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }
}

private struct LMSAttendanceSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let feed: LMSFeed
    let cmid: Int
    let courseTitle: String
    let language: AppLanguage
    let onOpenURL: (URL) -> Void

    @State private var report: LMSAttendanceReport?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var isVI: Bool { language == .vi }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                if isLoading && report == nil {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 40)
                } else if let errorMessage, report == nil {
                    VAUErrorRetryView(
                        title: L10n.string("common.error", language: language),
                        message: errorMessage,
                        retryTitle: L10n.string("common.retry", language: language)
                    ) {
                        Task { await load(force: true) }
                    }
                } else if let report {
                    MetricStrip(
                        items: [
                            MetricTileItem(
                                id: "lms-att-taken",
                                label: isVI ? "Đã điểm danh" : "Taken",
                                value: report.takenSessions ?? "0",
                                tone: .blue
                            ),
                            MetricTileItem(
                                id: "lms-att-points",
                                label: isVI ? "Điểm" : "Points",
                                value: report.pointsSummary ?? "0",
                                tone: .neutral
                            ),
                            MetricTileItem(
                                id: "lms-att-pct",
                                label: isVI ? "Tỷ lệ" : "Rate",
                                value: report.percentageSummary ?? "0%",
                                tone: .success
                            ),
                        ]
                    )

                    if report.sessions.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "checkmark.circle",
                            title: isVI ? "Chưa có buổi điểm danh" : "No Attendance Sessions"
                        )
                    } else {
                        ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                            VStack(spacing: 0) {
                                ForEach(Array(report.sessions.enumerated()), id: \.element.id) { idx, row in
                                    if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(row.dateText)
                                                .vauTextStyle(.footnoteMedium)
                                                .foregroundStyle(palette.primaryInk)
                                            Spacer()
                                            StatusPill(row.status, tone: row.status == "?" ? .neutral : .blue, compact: true)
                                        }
                                        HStack {
                                            Text(row.description)
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.secondaryInk)
                                            Spacer()
                                            Text(row.points)
                                                .vauTextStyle(.code)
                                                .foregroundStyle(palette.tertiaryInk)
                                        }
                                        if let submitURL = row.selfSubmitURL {
                                            Button {
                                                onOpenURL(submitURL)
                                            } label: {
                                                Label(isVI ? "Tự điểm danh ngay" : "Submit Attendance", systemImage: "checkmark.seal.fill")
                                                    .vauTextStyle(.footnoteMedium)
                                                    .foregroundStyle(palette.onAccent)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 6)
                                                    .background(palette.accentBlue, in: Capsule())
                                            }
                                            .buttonStyle(.obsidianPressable)
                                            .padding(.top, 4)
                                        }
                                    }
                                    .padding(VAUSpacing.md)
                                }
                            }
                        }
                    }
                }
            }
            .padding(VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(isVI ? "Điểm danh · \(courseTitle)" : "Attendance")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
        }
        .task { await load(force: false) }
    }

    private func load(force: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            report = try await feed.loadAttendance(cmid: cmid, force: force)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private struct LMSPageReaderSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let page: LMSPageItem
    let language: AppLanguage
    let onOpenURL: (URL) -> Void

    var body: some View {
        let plain = LMSHTMLFormatter.plainText(from: page.contentHTML)
        let links = LMSHTMLFormatter.extractLinks(from: page.contentHTML)

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    Text(plain.isEmpty ? page.name : plain)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.primaryInk)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !links.isEmpty {
                    ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            ForEach(links, id: \.url) { link in
                                Button {
                                    onOpenURL(link.url)
                                } label: {
                                    Label(link.label, systemImage: "arrow.up.right.square")
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.accentBlue)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(page.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
        }
    }
}

struct LMSFileViewerSheet<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let title: String
    let fileURL: URL
    let isPDF: Bool
    let language: AppLanguage
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var currentPage = 1
    @State private var totalPages = 1
    @State private var theme: ReaderTheme = .light
    @State private var searchController = LibraryPDFSearchController()

    var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()
            if isPDF {
                let context = LibraryPDFReaderContext(
                    bookID: "lms-\(fileURL.lastPathComponent)",
                    fileURL: fileURL,
                    data: Data(),
                    searchController: searchController
                ) { pages, _ in
                    if pages > 0 { totalPages = pages }
                }
                pdfContent(context, $currentPage, theme)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LMSQuickLookPreview(fileURL: fileURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottom) {
            if isPDF && totalPages > 1 {
                Text("\(language == .en ? "Page" : "Trang") \(currentPage) / \(totalPages)")
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.primaryInk)
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.xs)
                    .vauFloatingGlass(in: Capsule(), interactive: false)
                    .padding(.bottom, VAUSpacing.md)
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: fileURL) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}

private struct IdentifiableInt: Identifiable {
    let value: Int
    var id: Int { value }
}

private func lmsMimeType(for url: URL) -> String {
    switch url.pathExtension.lowercased() {
    case "pdf": "application/pdf"
    case "png": "image/png"
    case "jpg", "jpeg": "image/jpeg"
    case "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    case "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    case "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    case "zip": "application/zip"
    default: "application/octet-stream"
    }
}
