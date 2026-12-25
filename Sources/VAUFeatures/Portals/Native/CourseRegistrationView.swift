import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

/// Native Obsidian & Flight port of `sv.vau.edu.vn` — Đăng ký học phần & Chương trình khung.
/// Authenticates once through the app's stored credentials (`SVStudentPortalEndpoints`);
/// the student never sees a second login screen.
public struct CourseRegistrationView: View {
    private enum SectionTab: String, CaseIterable {
        case courses
        case enrolled
        case weeklyGrid
        case framework

        func title(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .courses: return isVI ? "Mở lớp" : "Open Courses"
            case .enrolled: return isVI ? "Đã đăng ký" : "Enrolled"
            case .weeklyGrid: return isVI ? "Lịch tuần" : "Week Grid"
            case .framework: return isVI ? "CT khung" : "Curriculum"
            }
        }

        var symbol: String {
            switch self {
            case .courses: "books.vertical"
            case .enrolled: "checklist.checked"
            case .weeklyGrid: "calendar.day.timeline.leading"
            case .framework: "chart.bar.doc.horizontal"
            }
        }
    }

    private enum CourseFilterChip: String, CaseIterable {
        case all, required, elective, unregistered

        func label(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .all: return isVI ? "Tất cả" : "All"
            case .required: return isVI ? "Bắt buộc" : "Required"
            case .elective: return isVI ? "Tự chọn" : "Elective"
            case .unregistered: return isVI ? "Chưa ĐK" : "Pending"
            }
        }
    }

    fileprivate enum ConfirmationAction: Identifiable {
        case enroll(course: SVCourseOption, section: SVClassSection, detail: SVClassSectionDetail, practiceGroup: Int?)
        case cancel(course: SVEnrolledCourse)

        var id: String {
            switch self {
            case let .enroll(course, section, _, group):
                "enroll-\(course.id)-\(section.guid)-\(group ?? 0)"
            case let .cancel(course):
                "cancel-\(course.id)"
            }
        }

        var isDestructive: Bool {
            if case .cancel = self { return true }
            return false
        }
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let environment: AppEnvironment
    private let platformBridge: any PlatformBridge
    private let studentCode: String?
    private let language: AppLanguage
    private let onFocusRoom: (String) -> Void
    private let onOpenSemesterProgress: () -> Void
    private let onOpenTuition: () -> Void

    @State private var activeTab: SectionTab = .courses
    @State private var semesters: [SVSemesterOption] = []
    @State private var selectedSemesterID: String = "50"
    @State private var registrationType: SVRegistrationType = .new

    @State private var windowCheck: SVWindowCheck?
    @State private var courses: [SVCourseOption] = []
    @State private var enrollmentSummary: SVEnrollmentSummary?
    @State private var frameworkProgram: SVFrameworkProgram?
    @State private var scheduleByGUID: [String: [SVScheduleSlot]] = [:]

    @State private var isLoadingBootstrap = true
    @State private var isLoadingTermData = false
    @State private var isLoadingFramework = false
    @State private var isLoadingSchedules = false
    @State private var termErrorMessage: String?
    @State private var frameworkErrorMessage: String?

    @State private var courseSearch = ""
    @State private var courseFilter: CourseFilterChip = .all

    @State private var selectedCourse: SVCourseOption?
    @State private var sectionsByCourseID: [String: [SVClassSection]] = [:]
    @State private var detailBySectionGUID: [String: SVClassSectionDetail] = [:]
    @State private var isLoadingSections = false
    @State private var isLoadingDetail = false
    @State private var sectionsErrorMessage: String?
    @State private var onlyConflictFree = false

    @State private var previewDetail: SVClassSectionDetail?
    @State private var previewCourseName: String = ""
    @State private var previewClassCode: String = ""
    @State private var previewPracticeGroup: Int?

    @State private var scheduleSheetCourse: SVEnrolledCourse?
    @State private var pendingAction: ConfirmationAction?
    @State private var isSubmittingMutation = false
    @State private var toastBanner: (message: String, isError: Bool)?

    @Namespace private var tabNamespace

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        studentCode: String?,
        language: AppLanguage,
        onFocusRoom: @escaping (String) -> Void,
        onOpenSemesterProgress: @escaping () -> Void,
        onOpenTuition: @escaping () -> Void
    ) {
        self.environment = environment
        self.platformBridge = platformBridge
        self.studentCode = studentCode
        self.language = language
        self.onFocusRoom = onFocusRoom
        self.onOpenSemesterProgress = onOpenSemesterProgress
        self.onOpenTuition = onOpenTuition
    }

    private var isVI: Bool { language == .vi }

    private var endpoints: SVStudentPortalEndpoints {
        SVStudentPortalEndpoints(environment: environment, platformBridge: platformBridge)
    }

    private var selectedTermName: String {
        semesters.first { $0.id == selectedSemesterID }?.name ?? (isVI ? "Đợt đăng ký" : "Term")
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                if let toastBanner {
                    feedbackToast(message: toastBanner.message, isError: toastBanner.isError)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if semesters.isEmpty {
                    if isLoadingBootstrap {
                        svSkeletonCards
                    } else if let termErrorMessage {
                        VAUErrorRetryView(
                            title: isVI ? "Chưa tải được đợt đăng ký" : "Registration Terms Unavailable",
                            message: termErrorMessage,
                            retryTitle: isVI ? "Thử lại" : "Retry"
                        ) { Task { await loadInitial() } }
                    }
                } else {
                    termControlCard
                    tabBar

                    switch activeTab {
                    case .courses: coursesTabContent
                    case .enrolled: enrolledTabContent
                    case .weeklyGrid: weeklyGridTabContent
                    case .framework: frameworkTabContent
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
        .navigationTitle(isVI ? "Đăng ký học phần" : "Course Registration")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: onOpenSemesterProgress) {
                    Label(isVI ? "Lịch toàn kỳ" : "Full semester", systemImage: "calendar.badge.clock")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .refreshable { await reloadAll() }
        .task { await loadInitial() }
        .onChange(of: selectedSemesterID) { _, _ in
            guard !isLoadingBootstrap else { return }
            Task { await changeTerm() }
        }
        .onChange(of: registrationType) { _, _ in
            Task { await changeTerm() }
        }
        .onChange(of: activeTab) { _, next in
            if next == .framework && frameworkProgram == nil && !isLoadingFramework {
                Task { await loadFrameworkProgram() }
            }
            if next == .weeklyGrid {
                Task { await loadEnrolledSchedules() }
            }
        }
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: activeTab)
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: toastBanner?.message)
        .vauSensoryFeedback(trigger: activeTab, style: .selection)
        .sheet(item: $selectedCourse) { course in
            SVClassPickerSheet(
                course: course,
                sections: sectionsByCourseID[course.id] ?? [],
                detailBySectionGUID: detailBySectionGUID,
                isLoadingSections: isLoadingSections,
                isLoadingDetail: isLoadingDetail,
                errorMessage: sectionsErrorMessage,
                onlyConflictFree: $onlyConflictFree,
                language: language,
                onRetry: { Task { await loadSections(for: course, force: true) } },
                onSelectSection: { section in
                    Task { await loadDetail(for: section, masterCourseCode: course.masterCourseCode) }
                },
                onPreviewOnGrid: { section, detail, group in
                    previewDetail = detail
                    previewCourseName = course.name
                    previewClassCode = section.classCode
                    previewPracticeGroup = group
                    selectedCourse = nil
                    activeTab = .weeklyGrid
                },
                onRequestEnroll: { section, detail, group in
                    pendingAction = .enroll(course: course, section: section, detail: detail, practiceGroup: group)
                },
                onFocusRoom: onFocusRoom
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $scheduleSheetCourse) { course in
            SVCourseScheduleSheet(
                course: course,
                slots: scheduleByGUID[course.scheduleGUID ?? course.enrollmentGUID] ?? [],
                language: language,
                onFocusRoom: onFocusRoom
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $pendingAction) { action in
            SVConfirmationSheet(
                action: action,
                isSubmitting: isSubmittingMutation,
                language: language,
                onCancel: { pendingAction = nil },
                onConfirm: { Task { await execute(action: action) } }
            )
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Header

    private func feedbackToast(message: String, isError: Bool) -> some View {
        let tint = isError ? palette.danger : palette.success
        return HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(tint)
            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(palette.primaryInk)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { toastBanner = nil } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(palette.secondaryInk)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(tint.opacity(palette.isDark ? 0.16 : 0.10), in: .rect(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(tint.opacity(0.45), lineWidth: 0.75)
        )
    }

    // MARK: - Term & Registration Type Control

    private var termControlCard: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack(spacing: VAUSpacing.xs) {
                Menu {
                    Picker(isVI ? "Đợt đăng ký" : "Registration term", selection: $selectedSemesterID) {
                        ForEach(semesters) { Text($0.name).tag($0.id) }
                    }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        Text(selectedTermName).font(VAUType.headline)
                        Image(systemName: "chevron.up.chevron.down").font(VAUType.footnoteMedium)
                    }
                    .foregroundStyle(palette.primaryInk).frame(minHeight: 44)
                }
                Spacer(minLength: 0)
                Menu {
                    Picker(isVI ? "Hình thức" : "Registration type", selection: $registrationType) {
                        ForEach(SVRegistrationType.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    Label(registrationType.label, systemImage: "slider.horizontal.3")
                        .font(VAUType.subheadline).foregroundStyle(palette.accentBlue)
                        .frame(minHeight: 44)
                }
            }
            if activeTab == .courses || activeTab == .enrolled {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                                Text(isVI ? "Đã đăng ký" : "Enrolled").font(VAUType.footnoteMedium)
                                    .foregroundStyle(palette.secondaryInk)
                                Text(enrollmentSummary.map { isVI ? "\($0.totalCredits) tín chỉ" : "\($0.totalCredits) credits" } ?? "—")
                                    .font(VAUType.title).foregroundStyle(palette.primaryInk)
                                    .contentTransition(.numericText())
                            }
                            Spacer()
                            if isLoadingTermData {
                                ProgressView()
                            } else if let windowCheck {
                                Label(windowCheck.isOpen ? (isVI ? "Đang mở" : "Open") : (isVI ? "Đã đóng" : "Closed"),
                                      systemImage: windowCheck.isOpen ? "checkmark.circle" : "lock")
                                    .font(VAUType.footnoteMedium)
                                    .foregroundStyle(windowCheck.isOpen ? palette.success : palette.warning)
                            }
                        }
                        if let message = windowCheck?.message, !message.isEmpty {
                            Text(message).font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                        }
                        ObsidianDivider()
                        Button(action: onOpenTuition) {
                            HStack {
                                Label(isVI ? "Học phí" : "Tuition", systemImage: "creditcard")
                                Spacer()
                                Text(enrollmentSummary?.totalTuition.map(Self.formatVND) ?? "—").monospacedDigit()
                                Image(systemName: "chevron.right").font(VAUType.footnoteMedium)
                            }
                            .font(VAUType.subheadline).foregroundStyle(palette.primaryInk)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(SectionTab.allCases, id: \.self) { tab in
                let active = activeTab == tab
                Button { activeTab = tab } label: {
                    VStack(spacing: VAUSpacing.xs) {
                        Image(systemName: tab.symbol).font(VAUType.headline)
                            .symbolVariant(active ? .fill : .none)
                        Text(tab.title(language: language)).font(VAUType.footnoteMedium)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(active ? palette.accentBlue : palette.secondaryInk)
                    .padding(.vertical, VAUSpacing.sm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if active {
                            Capsule().fill(palette.accentBlue).frame(height: 3)
                                .matchedGeometryEffect(id: "registration", in: tabNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(alignment: .bottom) { ObsidianDivider() }
    }

    @ViewBuilder
    private var coursesTabContent: some View {
        if isLoadingTermData && courses.isEmpty {
            svSkeletonCards
        } else if let termErrorMessage, courses.isEmpty {
            VAUErrorRetryView(
                title: isVI ? "Chưa tải được danh sách môn" : "Courses Unavailable",
                message: termErrorMessage, retryTitle: isVI ? "Thử lại" : "Retry"
            ) { Task { await loadTermData() } }
        } else {
            let filtered = filteredCourses
            HStack(spacing: VAUSpacing.xs) {
                RegistrationSearch(text: $courseSearch, prompt: isVI ? "Tìm tên hoặc mã học phần" : "Find a course")
                Menu {
                    Picker(isVI ? "Loại học phần" : "Course type", selection: $courseFilter) {
                        ForEach(CourseFilterChip.allCases, id: \.self) { Text($0.label(language: language)).tag($0) }
                    }
                } label: {
                    Image(systemName: courseFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                        .font(VAUType.headline).foregroundStyle(palette.accentBlue)
                        .frame(width: 44, height: 44)
                        .background(palette.surface, in: .rect(cornerRadius: VAURadius.control))
                }
                .accessibilityLabel(isVI ? "Lọc học phần" : "Filter courses")
            }
            HStack {
                Text(isVI ? "\(filtered.count) học phần mở lớp" : "\(filtered.count) open courses")
                    .font(VAUType.headline).foregroundStyle(palette.primaryInk)
                Spacer()
                if courseFilter != .all {
                    Button { courseFilter = .all } label: {
                        Label(courseFilter.label(language: language), systemImage: "xmark.circle.fill").font(VAUType.footnote)
                    }
                }
            }
            if filtered.isEmpty {
                VAUEmptyStateView(systemImage: "magnifyingglass",
                                  title: isVI ? "Không tìm thấy môn học" : "No Matching Courses",
                                  message: isVI ? "Thử đổi đợt đăng ký hoặc bộ lọc." : "Try another term or filter.")
            } else {
                ObsidianCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(filtered) { course in
                            if course.id != filtered.first?.id { ObsidianDivider(inset: VAUSpacing.md) }
                            Button {
                                selectedCourse = course
                                Task { await loadSections(for: course) }
                            } label: {
                                HStack(spacing: VAUSpacing.sm) {
                                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                                        Text(course.name).font(VAUType.headline).foregroundStyle(palette.primaryInk)
                                        let category = course.isRequired ? (isVI ? "Bắt buộc" : "Required") : (isVI ? "Tự chọn" : "Elective")
                                        Text("\(course.code) · \(category)").font(VAUType.footnote)
                                            .foregroundStyle(palette.secondaryInk)
                                        if let requirement = course.prerequisiteText, !requirement.isEmpty {
                                            Text((isVI ? "Điều kiện  " : "Requires  ") + requirement)
                                                .font(VAUType.footnote).foregroundStyle(palette.tertiaryInk)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    Text("\(course.credits) \(isVI ? "TC" : "cr")")
                                        .font(VAUType.metricCompact).foregroundStyle(palette.accentBlue)
                                    Image(systemName: "chevron.right").font(VAUType.footnoteMedium)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                .multilineTextAlignment(.leading)
                                .padding(VAUSpacing.md).contentShape(Rectangle())
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
            }
        }
    }

    private var filteredCourses: [SVCourseOption] {
        let query = courseSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return courses.filter { course in
            switch courseFilter {
            case .all: break
            case .required: guard course.isRequired else { return false }
            case .elective: guard !course.isRequired else { return false }
            case .unregistered:
                guard !([course.code] + course.courseCodes).contains(where: { enrollmentSummary?.enrollment(for: $0) != nil }) else { return false }
            }
            return query.isEmpty || course.code.contains(query) || course.name.localizedStandardContains(query)
                || course.subjectCode.contains(query) || course.courseCodes.contains(query)
        }
    }

    // MARK: - Tab 2: Enrolled Courses

    @ViewBuilder
    private var enrolledTabContent: some View {
        if let summary = enrollmentSummary {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack {
                    Text(isVI ? "Lớp đã đăng ký (\(summary.courses.count))" : "Enrolled Classes (\(summary.courses.count))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.primaryInk)
                    Spacer()
                    if isLoadingSchedules {
                        ProgressView().controlSize(.small)
                    }
                }

                if summary.courses.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "checklist",
                        title: isVI ? "Chưa có lớp đã đăng ký" : "No Enrollments Yet",
                        message: isVI ? "Chọn môn mở lớp để đăng ký học phần." : "Pick an open course to enroll."
                    )
                } else {
                    ForEach(Array(summary.courses.enumerated()), id: \.element.id) { index, course in
                        svEnrolledCard(course)
                            .vauEntrance(visible: true, index: min(index, VAUAnimation.maxStaggerIndex))
                    }
                }
            }
        } else if isLoadingTermData {
            svSkeletonCards
        } else {
            VAUErrorRetryView(
                title: isVI ? "Chưa tải được lớp đã đăng ký" : "Enrollments Unavailable",
                message: termErrorMessage ?? "",
                retryTitle: isVI ? "Thử lại" : "Retry"
            ) { Task { await loadTermData() } }
        }
    }

    private func svEnrolledCard(_ course: SVEnrolledCourse) -> some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Text(course.name).font(VAUType.headline).foregroundStyle(palette.primaryInk)
                Text("\(course.classCode) · \(course.credits) \(isVI ? "tín chỉ" : "credits")")
                    .font(VAUType.code).foregroundStyle(palette.secondaryInk)
                if let group = course.practiceGroup, !group.isEmpty, group != "0" {
                    Text(isVI ? "Nhóm thực hành \(group)" : "Lab group \(group)").font(VAUType.footnote)
                }
                if let tuition = course.tuition {
                    HStack {
                        Text(Self.formatVND(tuition)).font(VAUType.metricCompact)
                        Spacer()
                        Text(course.isPaid ? (isVI ? "Đã thanh toán" : "Paid") : (isVI ? "Chưa thanh toán" : "Unpaid"))
                            .foregroundStyle(course.isPaid ? palette.success : palette.warning)
                            .font(VAUType.footnoteMedium)
                    }
                }
                if !course.isPaid, let due = course.paymentDeadline, !due.isEmpty {
                    Text((isVI ? "Hạn thanh toán  " : "Due  ") + due).font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                }
                let registration = [course.registrationStatus, course.registeredDate].compactMap { $0 }.filter { !$0.isEmpty }
                if !registration.isEmpty {
                    Text(registration.joined(separator: " · ")).font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                }
                ObsidianDivider()
                HStack {
                    Button { scheduleSheetCourse = course } label: {
                        Label(isVI ? "Xem lịch học" : "Schedule", systemImage: "calendar")
                            .foregroundStyle(palette.accentBlue).frame(minHeight: 44)
                    }
                    Spacer()
                    if course.canCancel {
                        Button(role: .destructive) { pendingAction = .cancel(course: course) } label: {
                            Text(isVI ? "Hủy đăng ký" : "Cancel").foregroundStyle(palette.danger).frame(minHeight: 44)
                        }
                    }
                }
                .font(VAUType.subheadline)
                .buttonStyle(.obsidianPressable)
            }
        }
    }

    @ViewBuilder
    private var weeklyGridTabContent: some View {
        if isLoadingTermData || isLoadingSchedules {
            svSkeletonCards
        } else if let termErrorMessage, enrollmentSummary == nil {
            VAUErrorRetryView(title: isVI ? "Chưa tải được lịch" : "Schedule unavailable",
                              message: termErrorMessage, retryTitle: isVI ? "Thử lại" : "Retry") {
                Task { await loadTermData(); await loadEnrolledSchedules() }
            }
        } else {
            let entries = weeklyEntries
            let previewTitle = previewDetail.map { _ in
                [previewCourseName, previewClassCode, previewPracticeGroup.map { "Nhóm TH \($0)" }]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            }
            if entries.isEmpty && previewTitle == nil {
                VAUEmptyStateView(systemImage: "calendar", title: isVI ? "Chưa có lịch học" : "No schedule yet",
                                  message: isVI ? "Các buổi học sẽ xuất hiện khi lớp có lịch." : "Sessions appear once the timetable is published.")
            } else {
                CourseRegistrationWeeklyGrid(
                    entries: entries, language: language, previewLabel: previewTitle,
                    onClearPreview: { previewDetail = nil; previewPracticeGroup = nil },
                    onFocusRoom: onFocusRoom
                )
                .id(selectedSemesterID + (previewDetail?.guid ?? ""))
            }
        }
    }

    private var weeklyEntries: [WeeklyGridEntry] {
        var result = (enrollmentSummary?.courses ?? []).flatMap { course in
            let slots = scheduleByGUID[course.scheduleGUID ?? course.enrollmentGUID] ?? []
            return slots.enumerated().compactMap { index, slot in
                slot.weeklyEntry(id: "\(course.classCode)-\(index)", classCode: course.classCode, title: course.name)
            }
        }
        if let previewDetail {
            for (index, slot) in previewDetail.slots.enumerated() {
                if let group = slot.practiceGroup, let selected = previewPracticeGroup, group != selected { continue }
                if let entry = slot.weeklyEntry(id: "preview-\(index)", classCode: previewClassCode,
                                                title: previewCourseName, preview: true) {
                    result.append(entry)
                }
            }
        }
        return result
    }

    @ViewBuilder
    private var frameworkTabContent: some View {
        if isLoadingTermData || (isLoadingFramework && frameworkProgram == nil) {
            svSkeletonCards
        } else if let frameworkProgram {
            RegistrationCurriculum(program: frameworkProgram, summary: enrollmentSummary, language: language) { course in
                scheduleSheetCourse = course
            } findCourse: { course in
                courseSearch = course.code
                courseFilter = .all
                activeTab = .courses
            }
        } else {
            VAUErrorRetryView(
                title: isVI ? "Chưa tải được chương trình khung" : "Curriculum unavailable",
                message: frameworkErrorMessage ?? (isVI ? "Vui lòng thử lại." : "Please try again."),
                retryTitle: isVI ? "Thử lại" : "Retry"
            ) { Task { await loadFrameworkProgram() } }
        }
    }

    private var svSkeletonCards: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<4, id: \.self) { _ in
                ObsidianCard(padding: 14, cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(width: 110, height: 12)
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(height: 16)
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(width: 200, height: 10)
                    }
                }
                .redacted(reason: .placeholder)
            }
        }
    }

    private static func formatVND(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.groupingSeparator = "."
        return (formatter.string(from: NSNumber(value: value)) ?? "\(Int(value))") + " ₫"
    }

    // MARK: - Networking

    private func loadInitial() async {
        isLoadingBootstrap = true
        defer { isLoadingBootstrap = false }
        do {
            let options = try await endpoints.fetchRegistrationPage()
            semesters = options
            if !options.contains(where: { $0.id == selectedSemesterID }) {
                selectedSemesterID = options.first { $0.id == "50" }?.id ?? options.first?.id ?? ""
            }
            await loadTermData()
            await loadEnrolledSchedules()
            await loadFrameworkProgram()
        } catch {
            termErrorMessage = error.localizedDescription
        }
    }

    private func reloadAll() async {
        await loadInitial()
    }

    private func changeTerm() async {
        previewDetail = nil
        previewPracticeGroup = nil
        sectionsByCourseID.removeAll()
        detailBySectionGUID.removeAll()
        enrollmentSummary = nil
        courses = []
        windowCheck = nil
        await loadTermData()
        await loadEnrolledSchedules()
    }

    private func loadTermData() async {
        guard !selectedSemesterID.isEmpty else { return }
        isLoadingTermData = true
        termErrorMessage = nil
        let api = endpoints
        let semesterID = selectedSemesterID
        let regType = registrationType

        defer {
            if semesterID == selectedSemesterID && regType == registrationType { isLoadingTermData = false }
        }
        let check = try? await api.checkRegistrationWindow(semesterID: semesterID)
        guard semesterID == selectedSemesterID, regType == registrationType else { return }
        windowCheck = check

        do {
            let options = try await api.fetchRegistrableCourses(semesterID: semesterID, registrationType: regType)
            guard semesterID == selectedSemesterID, regType == registrationType else { return }
            courses = options
        } catch {
            guard semesterID == selectedSemesterID, regType == registrationType else { return }
            courses = []
            termErrorMessage = error.localizedDescription
        }

        let summary = try? await api.fetchEnrolledCourses(semesterID: semesterID, registrationType: regType)
        guard semesterID == selectedSemesterID, regType == registrationType else { return }
        enrollmentSummary = summary

        if termErrorMessage == nil && enrollmentSummary == nil {
            termErrorMessage = isVI
                ? "Không tải được dữ liệu đăng ký từ sv.vau.edu.vn."
                : "Could not load registration data from sv.vau.edu.vn."
        }
    }

    private func loadFrameworkProgram() async {
        isLoadingFramework = true
        frameworkErrorMessage = nil
        defer { isLoadingFramework = false }
        do {
            frameworkProgram = try await endpoints.fetchFrameworkProgram()
        } catch {
            frameworkErrorMessage = error.localizedDescription
        }
    }

    private func loadEnrolledSchedules() async {
        let api = endpoints
        let items = enrollmentSummary?.courses ?? []
        let missing = items.compactMap { course -> (String, String)? in
            guard let guid = course.scheduleGUID, !guid.isEmpty, scheduleByGUID[guid] == nil else { return nil }
            return (course.id, guid)
        }
        guard !missing.isEmpty else { return }
        isLoadingSchedules = true
        defer { isLoadingSchedules = false }
        await withTaskGroup(of: (String, [SVScheduleSlot]).self) { group in
            for (_, guid) in missing {
                group.addTask {
                    let slots = (try? await api.fetchEnrollmentSchedule(guid: guid)) ?? []
                    return (guid, slots)
                }
            }
            for await (guid, slots) in group {
                scheduleByGUID[guid] = slots
            }
        }
    }

    private func loadSections(for course: SVCourseOption, force: Bool = false) async {
        if !force, sectionsByCourseID[course.id] != nil { return }
        isLoadingSections = true
        sectionsErrorMessage = nil
        defer { isLoadingSections = false }
        do {
            let sections = try await endpoints.fetchClassSections(
                semesterID: selectedSemesterID,
                course: course,
                onlyConflictFree: onlyConflictFree,
                registrationType: registrationType
            )
            sectionsByCourseID[course.id] = sections
        } catch {
            sectionsErrorMessage = error.localizedDescription
        }
    }

    private func loadDetail(for section: SVClassSection, masterCourseCode: String?) async {
        if detailBySectionGUID[section.guid] != nil { return }
        isLoadingDetail = true
        defer { isLoadingDetail = false }
        do {
            let detail = try await endpoints.fetchClassSectionDetail(
                guid: section.guid,
                masterCourseCode: masterCourseCode ?? section.masterCourseCode
            )
            detailBySectionGUID[section.guid] = detail
        } catch {
            sectionsErrorMessage = error.localizedDescription
        }
    }

    private func execute(action: ConfirmationAction) async {
        isSubmittingMutation = true
        defer { isSubmittingMutation = false }
        do {
            let message: String?
            switch action {
            case let .enroll(course, section, detail, group):
                message = try await endpoints.enroll(
                    semesterID: selectedSemesterID,
                    registrationType: registrationType,
                    classGUID: section.guid,
                    practiceGroup: group,
                    masterCourseCode: detail.masterCourseCode ?? course.masterCourseCode
                )
            case let .cancel(course):
                message = try await endpoints.cancel(
                    enrollmentID: course.enrollmentID,
                    enrollmentGUID: course.enrollmentGUID
                )
            }
            pendingAction = nil
            toastBanner = (message ?? (isVI ? "Thao tác thành công." : "Done."), false)
            scheduleByGUID.removeAll()
            sectionsByCourseID.removeAll()
            detailBySectionGUID.removeAll()
            previewDetail = nil
            await loadTermData()
            await loadEnrolledSchedules()
        } catch {
            toastBanner = (error.localizedDescription, true)
        }
    }
}

// MARK: - Class Picker Sheet

private struct SVClassPickerSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let course: SVCourseOption
    let sections: [SVClassSection]
    let detailBySectionGUID: [String: SVClassSectionDetail]
    let isLoadingSections: Bool
    let isLoadingDetail: Bool
    let errorMessage: String?
    @Binding var onlyConflictFree: Bool
    let language: AppLanguage
    let onRetry: () -> Void
    let onSelectSection: (SVClassSection) -> Void
    let onPreviewOnGrid: (SVClassSection, SVClassSectionDetail, Int?) -> Void
    let onRequestEnroll: (SVClassSection, SVClassSectionDetail, Int?) -> Void
    let onFocusRoom: (String) -> Void

    @State private var selectedSectionGUID: String?
    @State private var selectedPracticeGroup: Int?

    private var isVI: Bool { language == .vi }

    private var selectedSection: SVClassSection? {
        sections.first { $0.guid == selectedSectionGUID }
    }

    private var selectedDetail: SVClassSectionDetail? {
        guard let guid = selectedSectionGUID else { return nil }
        return detailBySectionGUID[guid]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        StatusPill(course.code, tone: .blue, compact: true)
                        StatusPill("\(course.credits) TC", tone: .neutral, compact: true)
                        if course.isRequired {
                            StatusPill(isVI ? "Bắt buộc" : "Required", tone: .neutral, compact: true)
                        }
                    }
                    Text(course.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.primaryInk)
                    if let prereq = course.prerequisiteText, !prereq.isEmpty {
                        Text("\(isVI ? "Điều kiện:" : "Prerequisites:") \(prereq)")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    onlyConflictFree.toggle()
                    onRetry()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: onlyConflictFree ? "checkmark.square.fill" : "square")
                            .foregroundStyle(onlyConflictFree ? palette.accentBlue : palette.secondaryInk)
                        Text(isVI ? "Chỉ hiện lớp không trùng lịch" : "Conflict-free classes only")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.surface, in: .rect(cornerRadius: 10))
                }
                .buttonStyle(.obsidianPressable)

                if isLoadingSections && sections.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                } else if let errorMessage, sections.isEmpty {
                    VAUErrorRetryView(
                        title: isVI ? "Không tải được danh sách lớp" : "Classes Unavailable",
                        message: errorMessage,
                        retryTitle: isVI ? "Thử lại" : "Retry",
                        onRetry: onRetry
                    )
                } else if sections.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "rectangle.stack.badge.questionmark",
                        title: isVI ? "Không có lớp mở" : "No Open Sections",
                        message: isVI ? "Thử tắt bộ lọc không trùng lịch." : "Try disabling the conflict-free filter."
                    )
                } else {
                    Text(isVI ? "Chọn lớp học phần (\(sections.count))" : "Select a Class (\(sections.count))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.primaryInk)

                    ForEach(Array(sections.enumerated()), id: \.element.guid) { index, section in
                        svSectionCard(section, index: index)
                            .vauEntrance(visible: true, index: min(index, VAUAnimation.maxStaggerIndex))
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
        .onChange(of: onlyConflictFree) { _, _ in selectedSectionGUID = nil }
    }

    private func svSectionCard(_ section: SVClassSection, index: Int) -> some View {
        let expanded = selectedSectionGUID == section.guid
        let detail = detailBySectionGUID[section.guid]
        return ObsidianCard(padding: 0, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        selectedSectionGUID = expanded ? nil : section.guid
                        selectedPracticeGroup = nil
                    }
                    if !expanded { onSelectSection(section) }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.classCode.isEmpty ? (isVI ? "Lớp học phần" : "Class") : section.classCode)
                                .font(.subheadline.weight(.bold).monospaced())
                                .foregroundStyle(palette.primaryInk)
                            Text(section.courseName)
                                .font(.caption)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(2)
                            if !section.statusText.isEmpty {
                                StatusPill(
                                    section.statusText,
                                    tone: section.isLocked ? .danger : .success,
                                    compact: true
                                )
                            }
                        }
                        Spacer(minLength: 2)
                        VStack(alignment: .trailing, spacing: 5) {
                            if let remaining = section.seatsRemaining, let max = section.maxSeats {
                                Text("\(remaining)/\(max)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(remaining > 0 ? palette.success : palette.danger)
                                Text(isVI ? "chỗ trống" : "seats left")
                                    .font(.caption2)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(palette.tertiaryInk)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                    }
                    .padding(13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if expanded {
                    ObsidianDivider()
                    VStack(alignment: .leading, spacing: 10) {
                        if isLoadingDetail && detail == nil {
                            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                        } else if let detail {
                            if detail.requiresPracticeGroup && !detail.practiceGroups.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(isVI ? "Chọn nhóm thực hành" : "Choose Practice Group")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.secondaryInk)
                                    HStack(spacing: 6) {
                                        ForEach(detail.practiceGroups, id: \.self) { group in
                                            let active = selectedPracticeGroup == group
                                            Button {
                                                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                                    selectedPracticeGroup = group
                                                }
                                            } label: {
                                                Text("Nhóm \(group)")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(active ? palette.accentBlue : palette.elevatedSurface, in: Capsule())
                                            }
                                            .buttonStyle(.obsidianPressable)
                                        }
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text(isVI ? "Lịch học" : "Schedule")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryInk)
                                ForEach(detail.slots) { slot in
                                    svSlotRow(slot)
                                }
                            }

                            HStack(spacing: 8) {
                                Button {
                                    onPreviewOnGrid(section, detail, selectedPracticeGroup)
                                } label: {
                                    Label(isVI ? "Xem lịch tuần" : "Week Grid", systemImage: "calendar.day.timeline.leading")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.primaryInk)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 8)
                                        .background(palette.elevatedSurface, in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)

                                Spacer()

                                Button {
                                    onRequestEnroll(section, detail, selectedPracticeGroup)
                                } label: {
                                    Text(isVI ? "Đăng ký" : "Enroll")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(detail.canEnroll ? palette.accentBlue : palette.tertiaryInk, in: Capsule())
                                }
                                .buttonStyle(.obsidianPressable)
                                .disabled(!detail.canEnroll)
                            }
                        } else {
                            Text(isVI ? "Không tải được chi tiết lịch học." : "Could not load class schedule.")
                                .font(.caption)
                                .foregroundStyle(palette.danger)
                        }
                    }
                    .padding(13)
                }
            }
        }
    }

    private func svSlotRow(_ slot: SVScheduleSlot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text([slot.dayLabel, slot.periodLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                Spacer()
                if let room = slot.room, !room.isEmpty, !room.localizedCaseInsensitiveContains("online") {
                    Button { onFocusRoom(room) } label: {
                        Text(room)
                            .font(.caption2.monospaced().weight(.semibold))
                            .foregroundStyle(palette.accentBlue)
                    }
                    .buttonStyle(.plain)
                }
            }
            let meta = [slot.campus, slot.building, slot.lecturer, slot.dateRangeLabel]
                .compactMap { $0 }.filter { !$0.isEmpty }
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(palette.tertiaryInk)
            }
        }
        .padding(9)
        .background(palette.elevatedSurface.opacity(0.6), in: .rect(cornerRadius: 10))
    }
}

// MARK: - Enrolled Schedule Sheet

private struct SVCourseScheduleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.vauPalette) private var palette
    let course: SVEnrolledCourse
    let slots: [SVScheduleSlot]
    let language: AppLanguage
    let onFocusRoom: (String) -> Void

    private var isVI: Bool { language == .vi }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                VStack(alignment: .leading, spacing: 5) {
                    StatusPill(course.classCode, tone: .blue, compact: true)
                    Text(course.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.primaryInk)
                }
                if slots.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "calendar.badge.exclamationmark",
                        title: isVI ? "Chưa có lịch học chi tiết" : "No Schedule Available",
                        message: isVI ? "Lớp này chưa phát lịch hoặc đang chờ cập nhật." : "Schedule has not been published yet."
                    )
                } else {
                    ForEach(slots) { slot in
                        VStack(alignment: .leading, spacing: 4) {
                            Text([slot.dayLabel, slot.periodLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primaryInk)
                            let meta = [slot.room, slot.building, slot.campus, slot.lecturer]
                                .compactMap { $0 }.filter { !$0.isEmpty }
                            if !meta.isEmpty {
                                Text(meta.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                            if !slot.dateRangeLabel.isEmpty {
                                Text(slot.dateRangeLabel)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                            if let room = slot.room, !room.isEmpty, !room.localizedCaseInsensitiveContains("online") {
                                Button {
                                    onFocusRoom(room)
                                    dismiss()
                                } label: {
                                    Label(isVI ? "Xem phòng trên bản đồ" : "Locate Room", systemImage: "map.pin")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(palette.accentBlue)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surface, in: .rect(cornerRadius: 12))
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .background(palette.canvas)
    }
}

// MARK: - Confirmation Sheet

private struct SVConfirmationSheet: View {
    @Environment(\.vauPalette) private var palette
    let action: CourseRegistrationView.ConfirmationAction
    let isSubmitting: Bool
    let language: AppLanguage
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var isVI: Bool { language == .vi }

    private var titleText: String {
        switch action {
        case .enroll: return isVI ? "Xác nhận đăng ký" : "Confirm Enrollment"
        case .cancel: return isVI ? "Hủy đăng ký học phần?" : "Cancel Enrollment?"
        }
    }

    private var detailText: String {
        switch action {
        case let .enroll(course, section, _, group):
            let groupText = group.map { " · \(isVI ? "Nhóm TH" : "Lab") \($0)" } ?? ""
            return "\(course.name)\n\(course.code) · \(section.classCode)\(groupText)"
        case let .cancel(course):
            return "\(course.name)\n\(course.classCode)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            HStack(spacing: 10) {
                Image(systemName: action.isDestructive ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .font(.title2)
                    .foregroundStyle(action.isDestructive ? palette.danger : palette.accentBlue)
                Text(titleText)
                    .font(.headline)
                    .foregroundStyle(palette.primaryInk)
            }
            Text(detailText)
                .font(.subheadline)
                .foregroundStyle(palette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.elevatedSurface.opacity(0.6), in: .rect(cornerRadius: 12))

            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Text(isVI ? "Quay lại" : "Back")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(palette.elevatedSurface, in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isSubmitting)

                Button(action: onConfirm) {
                    HStack(spacing: 6) {
                        if isSubmitting { ProgressView().controlSize(.small) }
                        Text(action.isDestructive
                             ? (isVI ? "Hủy đăng ký" : "Cancel Enrollment")
                             : (isVI ? "Đăng ký ngay" : "Enroll Now"))
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(action.isDestructive ? palette.danger : palette.accentBlue, in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isSubmitting)
            }
        }
        .padding(VAUSpacing.lg)
        .background(palette.canvas)
    }
}
