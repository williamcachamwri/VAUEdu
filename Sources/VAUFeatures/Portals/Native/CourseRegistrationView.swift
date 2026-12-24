import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

/// 100% Native Obsidian & Flight port of VAU Course Registration (`/course-registration/register`)
/// and Framework Program (`/course-registration/framework-program`) with live pre-registration
/// weekly conflict grid.
public struct CourseRegistrationView: View {
    private enum SectionTab: String, CaseIterable {
        case courses
        case weeklyGrid
        case registered
        case framework

        func title(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .courses: return isVI ? "Môn mở lớp" : "Open Courses"
            case .weeklyGrid: return isVI ? "Lưới tuần" : "Week Grid"
            case .registered: return isVI ? "Đã ĐK" : "Enrolled"
            case .framework: return isVI ? "CT Khung" : "Curriculum"
            }
        }
    }

    private enum CourseFilterChip: String, CaseIterable {
        case all
        case curriculum
        case required
        case elective
        case unregistered

        func label(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .all: return isVI ? "Tất cả" : "All"
            case .curriculum: return isVI ? "Trong CTK" : "In Plan"
            case .required: return isVI ? "Bắt buộc" : "Required"
            case .elective: return isVI ? "Tự chọn" : "Elective"
            case .unregistered: return isVI ? "Chưa ĐK" : "Pending"
            }
        }
    }

    private enum FrameworkStatusFilter: String, CaseIterable {
        case all
        case needStudy
        case passed
        case failed

        func label(language: AppLanguage) -> String {
            let isVI = language == .vi
            switch self {
            case .all: return isVI ? "Tất cả" : "All"
            case .needStudy: return isVI ? "Cần học" : "Remaining"
            case .passed: return isVI ? "Đạt" : "Passed"
            case .failed: return isVI ? "Không đạt" : "Failed"
            }
        }
    }

    fileprivate enum ConfirmationAction: Identifiable {
        case enroll(courseClass: RegistrableCourseClass, registrationType: CourseRegistrationType, practiceGroup: Int?)
        case transfer(courseClass: RegistrableCourseClass, sourceEnrollmentId: String, sourceCourseClassId: String, sourceVersion: Int, targetPracticeGroup: Int?)
        case changePracticeGroup(courseClass: RegistrableCourseClass, enrollmentId: String, version: Int, targetGroup: Int)
        case cancel(enrollment: ActiveCourseEnrollment)

        var id: String {
            switch self {
            case let .enroll(cls, _, g): return "enroll-\(cls.courseClassId)-\(g ?? 0)"
            case let .transfer(cls, src, _, _, g): return "transfer-\(src)-\(cls.courseClassId)-\(g ?? 0)"
            case let .changePracticeGroup(cls, eid, _, g): return "pg-\(eid)-\(cls.courseClassId)-\(g)"
            case let .cancel(e): return "cancel-\(e.enrollmentId)"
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
    private let onOpenSemesterProgress: () -> Void
    private let onOpenTuition: () -> Void

    @State private var activeTab: SectionTab = .courses
    @State private var overview: CourseRegistrationOverview?
    @State private var fallbackSemesterOverview: SemesterProgressOverview?
    @State private var frameworkProgram: FrameworkProgram?

    @State private var isLoadingOverview = false
    @State private var overviewNoticeTitle: String?
    @State private var overviewNoticeMessage: String?
    @State private var overviewIsClosed = false
    @State private var retryCountdownSeconds = 0

    @State private var isLoadingFramework = false
    @State private var frameworkErrorMessage: String?

    // Course list controls
    @State private var registrationMode: CourseRegistrationType = .new
    @State private var courseSearch = ""
    @State private var courseFilter: CourseFilterChip = .all

    // Selected course -> class picker sheet
    @State private var selectedCourse: RegistrableCourse?
    @State private var fetchedClassesByCourseKey: [String: [RegistrableCourseClass]] = [:]
    @State private var isLoadingClasses = false
    @State private var classesErrorMessage: String?
    @State private var selectedPracticeGroups: [String: Int] = [:]

    // Live candidate class preview overlaid on the Weekly Flight Grid
    @State private var previewClass: RegistrableCourseClass?
    @State private var previewPracticeGroup: Int?

    // Mutation confirmation & feedback
    @State private var pendingAction: ConfirmationAction?
    @State private var isSubmittingMutation = false
    @State private var toastBanner: (message: String, isError: Bool)?

    // Framework Program state
    @State private var frameworkSearch = ""
    @State private var frameworkFilter: FrameworkStatusFilter = .all
    @State private var expandedFrameworkSemesters: Set<String> = []

    // History expansion
    @State private var showHistoryList = false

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

    private var endpoints: CourseRegistrationEndpoints {
        CourseRegistrationEndpoints(environment: environment, platformBridge: platformBridge)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                headerBar

                if let toastBanner {
                    feedbackToast(message: toastBanner.message, isError: toastBanner.isError)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if retryCountdownSeconds > 0 {
                    rateLimitBanner
                }

                if let overview {
                    registrationTelemetryCard(overview)
                } else if let overviewNoticeTitle {
                    unavailableWindowCard(title: overviewNoticeTitle, message: overviewNoticeMessage ?? "")
                }

                tabBar

                switch activeTab {
                case .courses:
                    coursesTabContent
                case .weeklyGrid:
                    weeklyGridTabContent
                case .registered:
                    registeredTabContent
                case .framework:
                    frameworkTabContent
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
            await refreshCurrentTab()
        }
        .task {
            await loadInitial()
        }
        .onChange(of: activeTab) { _, next in
            if next == .framework && frameworkProgram == nil && !isLoadingFramework {
                Task { await loadFrameworkProgram() }
            }
        }
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: activeTab)
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: toastBanner?.message)
        .sheet(item: $selectedCourse) { course in
            CourseClassPickerSheet(
                course: course,
                classes: classesForCourse(course),
                classNameByCode: overview?.classNameByCode ?? [:],
                studentClassName: overview?.student.className,
                isLoading: isLoadingClasses,
                errorMessage: classesErrorMessage,
                isSubmitting: isSubmittingMutation,
                language: language,
                selectedPracticeGroups: $selectedPracticeGroups,
                onRetry: {
                    Task { await loadClassesIfNeeded(for: course, force: true) }
                },
                onPreviewOnGrid: { cls, group in
                    previewClass = cls
                    previewPracticeGroup = group
                    selectedCourse = nil
                    activeTab = .weeklyGrid
                },
                onRequestEnroll: { cls, regType, group in
                    pendingAction = .enroll(courseClass: cls, registrationType: regType, practiceGroup: group)
                },
                onRequestTransfer: { cls, group in
                    guard let srcEnroll = cls.transferFromEnrollmentId,
                          let srcClass = cls.transferFromCourseClassId
                    else { return }
                    pendingAction = .transfer(
                        courseClass: cls,
                        sourceEnrollmentId: srcEnroll,
                        sourceCourseClassId: srcClass,
                        sourceVersion: cls.transferFromEnrollmentVersion ?? 0,
                        targetPracticeGroup: group
                    )
                },
                onRequestChangePracticeGroup: { cls, targetGroup in
                    guard let eid = cls.activeEnrollmentId else { return }
                    pendingAction = .changePracticeGroup(
                        courseClass: cls,
                        enrollmentId: eid,
                        version: cls.activeEnrollmentVersion ?? 0,
                        targetGroup: targetGroup
                    )
                },
                onFocusRoom: onFocusRoom
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $pendingAction) { action in
            CourseRegistrationConfirmSheet(
                action: action,
                registeredCredits: overview?.registeredCredits ?? 0,
                maximumCredits: overview?.effectiveMaximumCredits,
                isSubmitting: isSubmittingMutation,
                language: language,
                onCancel: { pendingAction = nil },
                onConfirm: { reason in
                    Task { await execute(action: action, reason: reason) }
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Header & Telemetry

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            FlightHeading(
                isVI ? "Đăng ký học phần" : "Course Registration",
                route: .courseRegistration
            )
            Spacer(minLength: 4)
            Button(action: onOpenSemesterProgress) {
                Label(isVI ? "Lịch toàn kỳ" : "Full Term", systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(palette.accentBlue.opacity(palette.isDark ? 0.16 : 0.12), in: Capsule())
            }
            .buttonStyle(.obsidianPressable)
        }
    }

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

    private var rateLimitBanner: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(
                isVI
                    ? "Cổng ĐKHP đang đông sinh viên · Tự động thử lại sau \(retryCountdownSeconds)s..."
                    : "Registration server busy · Retrying in \(retryCountdownSeconds)s..."
            )
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(palette.warning)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.warning.opacity(palette.isDark ? 0.15 : 0.10), in: .rect(cornerRadius: 12))
    }

    private func registrationTelemetryCard(_ ov: CourseRegistrationOverview) -> some View {
        let status = ov.effectiveWindowStatus
        let statusTone: StatusPillTone = switch status {
        case .open: .success
        case .scheduled: .blue
        case .ended: .neutral
        case .disabled, .unconfigured: .warning
        }
        let maxCredits = ov.effectiveMaximumCredits
        let progress = maxCredits.map { min(1.0, Double(ov.registeredCredits) / Double(max(1, $0))) } ?? 0
        let overLimit = maxCredits.map { ov.registeredCredits > $0 } ?? false
        let barColor: Color = overLimit
            ? palette.danger
            : (ov.accessPolicy?.isAcademicWarningLimit == true || progress >= 0.85 ? palette.warning : palette.accentBlue)
        let breakdown = ov.creditsByType

        return ObsidianCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ov.semesterName.isEmpty ? (isVI ? "Đợt đăng ký học phần" : "Registration Window") : ov.semesterName)
                            .font(.headline)
                            .foregroundStyle(palette.primaryInk)
                        if let cls = ov.student.className, !cls.isEmpty {
                            Text("\(ov.student.studentCode) · \(cls)")
                                .font(.caption.monospaced())
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                    Spacer(minLength: 4)
                    StatusPill(
                        ov.accessPolicy?.isRestricted == true && status != .open
                            ? (isVI ? "Đang hạn chế" : "Restricted")
                            : status.label(language: language),
                        tone: ov.accessPolicy?.isRestricted == true ? .danger : statusTone
                    )
                }

                // Credit progress bar
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(isVI ? "Tín chỉ đã đăng ký" : "Registered Credits")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.secondaryInk)
                        Spacer()
                        Text(
                            maxCredits.map { "\(ov.registeredCredits) / \($0) TC" }
                                ?? "\(ov.registeredCredits) TC"
                        )
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(overLimit ? palette.danger : palette.primaryInk)
                    }
                    if maxCredits != nil {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.elevatedSurface)
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: max(8, geo.size.width * progress))
                            }
                        }
                        .frame(height: 6)
                    }
                    let parts = [
                        breakdown.new > 0 ? "\(isVI ? "Mới" : "New"): \(breakdown.new) TC" : nil,
                        breakdown.retake > 0 ? "\(isVI ? "Học lại" : "Retake"): \(breakdown.retake) TC" : nil,
                        breakdown.improve > 0 ? "\(isVI ? "Cải thiện" : "Improve"): \(breakdown.improve) TC" : nil,
                    ].compactMap { $0 }
                    if !parts.isEmpty {
                        Text(parts.joined(separator: " · "))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.tertiaryInk)
                    }
                }

                if let tuition = ov.totalEstimatedTuition {
                    ObsidianDivider()
                    HStack {
                        Label(
                            isVI ? "Học phí dự kiến" : "Estimated Tuition",
                            systemImage: "creditcard"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.secondaryInk)
                        Spacer()
                        Button(action: onOpenTuition) {
                            HStack(spacing: 4) {
                                Text(Self.formatVND(tuition))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(palette.accentBlue)
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let msg = ov.accessPolicy?.restrictionMessage, !msg.isEmpty {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(palette.danger)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.danger.opacity(0.10), in: .rect(cornerRadius: 10))
                }
            }
        }
    }

    private func unavailableWindowCard(title: String, message: String) -> some View {
        ObsidianCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: overviewIsClosed ? "clock.badge.checkmark" : "antenna.radiowaves.left.and.right.slash")
                        .font(.title3)
                        .foregroundStyle(overviewIsClosed ? palette.accentBlue : palette.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(palette.primaryInk)
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await loadOverview() }
                    } label: {
                        Label(isVI ? "Kiểm tra lại" : "Retry", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(palette.accentBlue, in: Capsule())
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(isLoadingOverview || retryCountdownSeconds > 0)

                    Button(action: onOpenSemesterProgress) {
                        Label(isVI ? "Xem lịch học toàn kỳ" : "Open Full Term", systemImage: "calendar")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(palette.elevatedSurface, in: Capsule())
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 3) {
            ForEach(SectionTab.allCases, id: \.self) { tab in
                let active = activeTab == tab
                Button {
                    activeTab = tab
                } label: {
                    Text(tab.title(language: language))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if active {
                                Capsule().fill(palette.primaryInk)
                                    .matchedGeometryEffect(id: "cr-section-tab", in: tabNamespace)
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

    // MARK: - Tab 1: Open Courses (Môn mở lớp)

    @ViewBuilder
    private var coursesTabContent: some View {
        if isLoadingOverview && overview == nil {
            skeletonCards
        } else if let overview {
            let coursesInMode = overview.courses.filter { $0.eligibleRegistrationType == registrationMode }
            let filtered = filterCourses(coursesInMode)

            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                // Registration mode selector (Học mới / Học lại / Cải thiện)
                HStack(spacing: 6) {
                    ForEach(CourseRegistrationType.allCases, id: \.self) { mode in
                        let count = overview.courses.filter { $0.eligibleRegistrationType == mode }.count
                        let active = registrationMode == mode
                        Button {
                            registrationMode = mode
                        } label: {
                            HStack(spacing: 4) {
                                Text(mode.label(language: language))
                                    .font(.caption.weight(.semibold))
                                Text("(\(count))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(active ? palette.canvas.opacity(0.8) : palette.tertiaryInk)
                            }
                            .foregroundStyle(active ? palette.canvas : palette.primaryInk)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(active ? palette.accentBlue : palette.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Search
                searchBox(
                    text: $courseSearch,
                    placeholder: isVI ? "Tìm mã môn hoặc tên học phần..." : "Search course code or name..."
                )

                // Filter chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(CourseFilterChip.allCases, id: \.self) { chip in
                            let active = courseFilter == chip
                            Button {
                                courseFilter = chip
                            } label: {
                                Text(chip.label(language: language))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(active ? palette.accentBlue : palette.secondaryInk)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        active ? palette.accentBlue.opacity(palette.isDark ? 0.18 : 0.12) : palette.surface,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if filtered.isEmpty {
                    ObsidianCard {
                        VStack(spacing: 6) {
                            VAUIcon("tray")
                                .font(.title2)
                                .foregroundStyle(palette.tertiaryInk)
                            Text(
                                isVI
                                    ? "Không có học phần nào phù hợp bộ lọc hiện tại."
                                    : "No courses match the current filters."
                            )
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.md)
                    }
                } else {
                    let requiredPending = filtered.filter { !$0.isRegistered && $0.isRequired == true }
                    let otherPending = filtered.filter { !$0.isRegistered && $0.isRequired != true }
                    let alreadyRegistered = filtered.filter(\.isRegistered)

                    if !requiredPending.isEmpty {
                        courseGroupSection(
                            title: isVI ? "Cần đăng ký — Bắt buộc" : "Required Courses",
                            courses: requiredPending
                        )
                    }
                    if !otherPending.isEmpty {
                        courseGroupSection(
                            title: isVI ? "Học phần tự chọn / đang mở" : "Elective & Open Courses",
                            courses: otherPending
                        )
                    }
                    if !alreadyRegistered.isEmpty {
                        courseGroupSection(
                            title: isVI ? "Đã đăng ký xong" : "Already Enrolled",
                            courses: alreadyRegistered
                        )
                    }
                }
            }
        } else {
            // Fallback quick-access to Full-Semester courses when registration window is closed
            if let fallback = fallbackSemesterOverview {
                ObsidianCard(padding: 14, cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(
                                isVI
                                    ? "Học phần đang học (\(fallback.selectedSemester?.name ?? ""))"
                                    : "Active Semester Courses"
                            )
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(palette.primaryInk)
                            Spacer()
                            Text("\(fallback.totalCredits) TC")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(palette.accentBlue)
                        }
                        ForEach(fallback.groupedCourses().prefix(8)) { g in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.subjectName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(palette.primaryInk)
                                    Text("\(g.courseSectionCode) · \(g.credits) TC · \(g.meetingCount) \(isVI ? "buổi" : "mtgs")")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(palette.secondaryInk)
                                }
                                Spacer()
                                StatusPill(g.sectionType.badgeLabel(language: language), tone: g.classBlocks.isEmpty ? .warning : .success)
                            }
                            if g.id != fallback.groupedCourses().prefix(8).last?.id {
                                ObsidianDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func courseGroupSection(title: String, courses: [RegistrableCourse]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(palette.secondaryInk)
                Spacer()
                Text("\(courses.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.tertiaryInk)
            }
            .padding(.horizontal, 4)

            ForEach(courses) { course in
                Button {
                    selectedCourse = course
                    Task { await loadClassesIfNeeded(for: course, force: false) }
                } label: {
                    ObsidianCard(padding: 14, cornerRadius: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(course.displayCode)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(palette.accentBlue)
                                Text("· \(course.credits) TC")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(palette.secondaryInk)
                                if course.isRequired == true {
                                    StatusPill(isVI ? "Bắt buộc" : "Req", tone: .blue)
                                } else if course.isRequired == false {
                                    StatusPill(isVI ? "Tự chọn" : "Elec", tone: .neutral)
                                }
                                Spacer(minLength: 4)
                                if course.isRegistered {
                                    StatusPill(isVI ? "Đã ĐK" : "Enrolled", tone: .success)
                                } else if course.enrollableClassCount > 0 {
                                    StatusPill("\(course.enrollableClassCount) \(isVI ? "lớp" : "cls")", tone: .blue)
                                }
                            }

                            Text(course.courseName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)

                            if course.prerequisites.hasUnmet {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(course.prerequisites.unmetRequirements) { req in
                                        Label(req.unmetDescription(language: language), systemImage: "exclamationmark.triangle.fill")
                                            .font(.caption)
                                            .foregroundStyle(palette.danger)
                                    }
                                }
                            } else if let prereqText = course.prerequisiteDisplayText, !prereqText.isEmpty {
                                Text("\(isVI ? "Điều kiện:" : "Req:") \(prereqText)")
                                    .font(.caption2)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                        }
                    }
                }
                .buttonStyle(.obsidianPressable(scale: 0.985))
            }
        }
    }

    // MARK: - Tab 2: Weekly Conflict Grid (Lưới tuần)

    private var weeklyGridTabContent: some View {
        let gridEntries: [WeeklyGridEntry] = {
            if let ov = overview, !ov.activeEnrollments.isEmpty || previewClass != nil {
                return CourseRegistrationOverview.buildWeeklyGridEntries(
                    enrollments: ov.activeEnrollments,
                    previewClass: previewClass,
                    previewPracticeGroup: previewPracticeGroup
                )
            }
            if let fallback = fallbackSemesterOverview {
                return fallback.weeklyGridEntries()
            }
            return []
        }()

        let previewTitle: String? = previewClass.map { cls in
            if let pg = previewPracticeGroup {
                return "\(cls.displayTitle) · \(cls.code) (\(isVI ? "Nhóm TH" : "Lab") \(pg))"
            }
            return "\(cls.displayTitle) · \(cls.code)"
        }

        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            if overview == nil, let fallback = fallbackSemesterOverview, let sem = fallback.selectedSemester {
                Text(
                    isVI
                        ? "Đang hiển thị lưới tiết toàn kỳ từ \(sem.name) để bạn kiểm tra khung giờ rảnh trước giờ G."
                        : "Showing your full-term weekly grid from \(sem.name)."
                )
                .font(.caption)
                .foregroundStyle(palette.secondaryInk)
            }

            CourseRegistrationWeeklyGrid(
                entries: gridEntries,
                language: language,
                previewLabel: previewTitle,
                onClearPreview: previewClass != nil ? {
                    previewClass = nil
                    previewPracticeGroup = nil
                } : nil,
                onFocusRoom: onFocusRoom
            )
        }
    }

    // MARK: - Tab 3: Active Enrollments & History (Đã đăng ký)

    @ViewBuilder
    private var registeredTabContent: some View {
        if let ov = overview {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                HStack {
                    Text(isVI ? "Lớp đã đăng ký (\(ov.activeEnrollments.count))" : "Enrolled Classes (\(ov.activeEnrollments.count))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.primaryInk)
                    Spacer()
                    if !ov.recentEvents.isEmpty {
                        Button {
                            withAnimation(reduceMotion ? nil : VAUAnimation.snappy) {
                                showHistoryList.toggle()
                            }
                        } label: {
                            Label(
                                showHistoryList
                                    ? (isVI ? "Ẩn lịch sử" : "Hide History")
                                    : (isVI ? "Lịch sử (\(ov.recentEvents.count))" : "History (\(ov.recentEvents.count))"),
                                systemImage: "clock.arrow.circlepath"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.accentBlue)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if ov.activeEnrollments.isEmpty {
                    ObsidianCard {
                        Text(isVI ? "Bạn chưa đăng ký lớp học phần nào trong đợt này." : "No active enrollments in this registration window.")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, VAUSpacing.md)
                    }
                } else {
                    ForEach(ov.activeEnrollments) { item in
                        enrollmentCard(item)
                    }
                }

                if showHistoryList && !ov.recentEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isVI ? "Lịch sử thao tác" : "Registration History")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(palette.secondaryInk)
                        ForEach(ov.recentEvents) { event in
                            ObsidianCard(padding: 12, cornerRadius: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        StatusPill(
                                            event.actionLabel(language: language),
                                            tone: event.action.lowercased() == "cancel" ? .danger : .blue
                                        )
                                        Text(event.courseClassCode)
                                            .font(.caption.monospaced().weight(.semibold))
                                            .foregroundStyle(palette.primaryInk)
                                        if let pg = event.practiceGroup {
                                            Text("· \(isVI ? "Nhóm TH" : "Lab") \(pg)")
                                                .font(.caption)
                                                .foregroundStyle(palette.secondaryInk)
                                        }
                                        Spacer()
                                        if let at = event.occurredAt, !at.isEmpty {
                                            Text(CourseRegistrationWeeklyGrid.formatShortDate(at))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(palette.tertiaryInk)
                                        }
                                    }
                                    Text("\(isVI ? "Thực hiện bởi" : "By"): \(event.sourceLabel(language: language))")
                                        .font(.caption2)
                                        .foregroundStyle(palette.secondaryInk)
                                    if let reason = event.reason, !reason.isEmpty {
                                        Text(reason)
                                            .font(.caption)
                                            .foregroundStyle(palette.primaryInk)
                                            .padding(.top, 2)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } else if let fallback = fallbackSemesterOverview {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    isVI
                        ? "Lớp học phần đã ghi nhận (\(fallback.selectedSemester?.name ?? ""))"
                        : "Recorded Enrolled Sections"
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(palette.primaryInk)
                ForEach(fallback.registeredSections) { sec in
                    ObsidianCard(padding: 12, cornerRadius: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(sec.courseSectionCode)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(palette.accentBlue)
                                Text("· \(sec.credits) TC")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryInk)
                                Spacer()
                                StatusPill(sec.sectionType.badgeLabel(language: language), tone: sec.sectionType == .scheduled ? .success : .warning)
                            }
                            Text(sec.subjectName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primaryInk)
                            if let lec = sec.lecturerDisplay, !lec.isEmpty {
                                Text("\(lec) · \(sec.meetingCount) \(isVI ? "buổi" : "sessions")")
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                        }
                    }
                }
            }
        } else {
            ObsidianCard {
                Text(isVI ? "Chưa có dữ liệu lớp đã đăng ký." : "No enrollment records available.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, VAUSpacing.md)
            }
        }
    }

    private func enrollmentCard(_ item: ActiveCourseEnrollment) -> some View {
        ObsidianCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(item.courseClassCode)
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundStyle(palette.accentBlue)
                    Text("· \(item.credits) TC")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                    if let pg = item.practiceGroup {
                        StatusPill("\(isVI ? "TH" : "Lab") \(pg)", tone: .success)
                    }
                    Spacer(minLength: 4)
                    if let statusLabel = item.courseClassStatus.label(language: language) {
                        StatusPill(
                            statusLabel,
                            tone: item.courseClassStatus == .locked || item.courseClassStatus == .cancelled ? .warning : .blue
                        )
                    }
                }

                Text(item.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)

                if !item.scheduleSummary.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(item.scheduleSummary.prefix(3)) { slot in
                            let room = slot.displayRoomCode ?? slot.roomName ?? "—"
                            Text("\(CourseScheduleConflict.shortDayLabel(slot.dayOfWeek, language: language)) · T\(slot.startPeriod)–\(slot.endPeriod) · \(room)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                }

                HStack(spacing: 10) {
                    if let fee = item.estimatedTuitionFee {
                        Text(Self.formatVND(fee))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(item.isPaid ? palette.success : palette.primaryInk)
                    }
                    if item.isPaid {
                        StatusPill(isVI ? "Đã đóng" : "Paid", tone: .success)
                    }
                    Spacer()
                    if item.canCancel {
                        Button(role: .destructive) {
                            pendingAction = .cancel(enrollment: item)
                        } label: {
                            Label(isVI ? "Hủy đăng ký" : "Drop", systemImage: "trash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.danger)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(palette.danger.opacity(palette.isDark ? 0.16 : 0.10), in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(isSubmittingMutation)
                    } else if let reason = item.cancelBlockReason, !reason.isEmpty {
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    // MARK: - Tab 4: Framework Program (Chương trình khung)

    @ViewBuilder
    private var frameworkTabContent: some View {
        if isLoadingFramework && frameworkProgram == nil {
            skeletonCards
        } else if let fp = frameworkProgram {
            let query = frameworkSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let semesters = fp.semesters.compactMap { sem -> FrameworkProgramSemester? in
                let filterCourse: (FrameworkProgramCourse) -> Bool = { c in
                    let matchesStatus: Bool = switch frameworkFilter {
                    case .all: true
                    case .needStudy: c.passed != true
                    case .passed: c.passed == true
                    case .failed: c.passed == false
                    }
                    let matchesQuery = query.isEmpty
                        || c.name.lowercased().contains(query)
                        || c.code.lowercased().contains(query)
                    return matchesStatus && matchesQuery
                }
                let req = sem.requiredCourses.filter(filterCourse)
                let el = sem.electiveCourses.filter(filterCourse)
                guard !req.isEmpty || !el.isEmpty else { return nil }
                return FrameworkProgramSemester(
                    id: sem.id,
                    semesterNumber: sem.semesterNumber,
                    label: sem.label,
                    totalCredits: sem.totalCredits,
                    requiredCredits: sem.requiredCredits,
                    electiveCredits: sem.electiveCredits,
                    requiredCourses: req,
                    electiveCourses: el
                )
            }

            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                // Roadmap progress header
                ObsidianCard(padding: 14, cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(fp.programName)
                            .font(.headline)
                            .foregroundStyle(palette.primaryInk)
                        if let major = fp.majorName, !major.isEmpty {
                            Text([major, fp.specializationName, fp.cohortYear].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(palette.secondaryInk)
                        }
                        HStack {
                            Text(isVI ? "Tiến độ tích lũy" : "Curriculum Progress")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.secondaryInk)
                            Spacer()
                            Text("\(fp.earnedCredits) / \(fp.totalCredits) TC")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(palette.accentBlue)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.elevatedSurface)
                                Capsule()
                                    .fill(palette.accentBlue)
                                    .frame(width: max(8, geo.size.width * fp.progressFraction))
                            }
                        }
                        .frame(height: 6)
                    }
                }

                searchBox(
                    text: $frameworkSearch,
                    placeholder: isVI ? "Tìm môn học trong chương trình khung..." : "Search curriculum courses..."
                )

                HStack(spacing: 6) {
                    ForEach(FrameworkStatusFilter.allCases, id: \.self) { f in
                        let active = frameworkFilter == f
                        Button {
                            frameworkFilter = f
                        } label: {
                            Text(f.label(language: language))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(active ? palette.primaryInk : palette.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(semesters) { sem in
                    frameworkSemesterCard(sem, isCurrent: sem.semesterNumber == fp.currentCurriculumSemesterNumber)
                }
            }
        } else {
            VAUErrorRetryView(
                title: isVI ? "Chưa tải được Chương trình khung" : "Framework Program Unavailable",
                message: frameworkErrorMessage
                    ?? (isVI ? "Hệ thống đang ưu tiên xử lý đăng ký học phần. Hãy thử lại sau vài giây." : "Please retry shortly."),
                retryTitle: isVI ? "Thử lại" : "Retry"
            ) {
                Task { await loadFrameworkProgram() }
            }
        }
    }

    private func frameworkSemesterCard(_ sem: FrameworkProgramSemester, isCurrent: Bool) -> some View {
        let isExpanded = expandedFrameworkSemesters.contains(sem.id) || !frameworkSearch.isEmpty
        return ObsidianCard(padding: 0, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : VAUAnimation.snappy) {
                        if expandedFrameworkSemesters.contains(sem.id) {
                            expandedFrameworkSemesters.remove(sem.id)
                        } else {
                            expandedFrameworkSemesters.insert(sem.id)
                        }
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(sem.label)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(palette.primaryInk)
                                if isCurrent {
                                    StatusPill(isVI ? "Kỳ hiện tại" : "Current", tone: .blue)
                                }
                            }
                            Text("\(sem.completedCredits)/\(sem.totalCredits) TC · \(sem.allCourses.count) \(isVI ? "môn" : "courses")")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.secondaryInk)
                        }
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(palette.secondaryInk)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    ObsidianDivider()
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(sem.allCourses) { c in
                            frameworkCourseRow(c)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private func frameworkCourseRow(_ c: FrameworkProgramCourse) -> some View {
        let tone: StatusPillTone = switch c.status {
        case "passed": .success
        case "failed": .danger
        case "studying": .blue
        default: .neutral
        }
        let statusText: String = switch c.status {
        case "passed": isVI ? "Đạt" : "Passed"
        case "failed": isVI ? "Không đạt" : "Failed"
        case "studying": isVI ? "Đang học" : "Studying"
        default: isVI ? "Chưa học" : "Pending"
        }

        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(c.code)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(palette.accentBlue)
                    Text("· \(c.credits) TC")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                    Text(c.isRequired ? (isVI ? "· Bắt buộc" : "· Req") : (isVI ? "· Tự chọn" : "· Elec"))
                        .font(.caption2)
                        .foregroundStyle(palette.tertiaryInk)
                }
                Text(c.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryInk)
                let prereqs = [
                    c.priorCourseText.map { "(a) \($0)" },
                    c.prerequisiteText.map { "(b) \($0)" },
                    c.parallelCourseText.map { "(c) \($0)" },
                ].compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespaces).hasSuffix(")") }
                if !prereqs.isEmpty {
                    Text(prereqs.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                StatusPill(statusText, tone: tone)
                if c.passed != true && overview != nil {
                    Button {
                        courseSearch = c.code
                        activeTab = .courses
                    } label: {
                        Text(isVI ? "Tìm lớp →" : "Find →")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.accentBlue)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(palette.elevatedSurface.opacity(0.6), in: .rect(cornerRadius: 12))
    }

    // MARK: - Helpers & Networking

    private func filterCourses(_ list: [RegistrableCourse]) -> [RegistrableCourse] {
        let q = courseSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return list.filter { c in
            switch courseFilter {
            case .all: break
            case .curriculum: guard c.inStudentCurriculum == true else { return false }
            case .required: guard c.isRequired == true else { return false }
            case .elective: guard c.isRequired == false else { return false }
            case .unregistered: guard !c.isRegistered else { return false }
            }
            guard !q.isEmpty else { return true }
            return c.courseName.lowercased().contains(q)
                || c.courseCode.lowercased().contains(q)
                || (c.subjectCode?.lowercased().contains(q) ?? false)
        }
    }

    private func classesForCourse(_ course: RegistrableCourse) -> [RegistrableCourseClass] {
        let key = course.courseKey.uppercased()
        if let fromOverview = overview?.availableClasses.filter({ $0.courseKey.uppercased() == key }),
           !fromOverview.isEmpty
        {
            return fromOverview
        }
        return fetchedClassesByCourseKey[key] ?? []
    }

    private func searchBox(text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(palette.tertiaryInk)
            TextField(placeholder, text: text)
                .font(.subheadline)
                .foregroundStyle(palette.primaryInk)
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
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

    private var skeletonCards: some View {
        VStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard(padding: 16, cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(width: 110, height: 12)
                        RoundedRectangle(cornerRadius: 6).fill(palette.elevatedSurface).frame(height: 18)
                        RoundedRectangle(cornerRadius: 5).fill(palette.elevatedSurface).frame(width: 200, height: 12)
                    }
                }
            }
        }
    }

    private func loadInitial() async {
        async let crTask: Void = loadOverview()
        async let semTask: Void = loadFallbackSemester()
        _ = await (crTask, semTask)
    }

    private func refreshCurrentTab() async {
        switch activeTab {
        case .framework:
            await loadFrameworkProgram()
        default:
            await loadOverview()
            await loadFallbackSemester()
        }
    }

    private func loadFallbackSemester() async {
        if let sem = try? await endpoints.fetchSemesterProgressOverview(studentCode: studentCode) {
            fallbackSemesterOverview = sem
        }
    }

    private func loadOverview() async {
        isLoadingOverview = true
        defer { isLoadingOverview = false }
        do {
            var loaded = try await endpoints.fetchOverview(includeAvailableClasses: false)
            overviewNoticeTitle = nil
            overviewNoticeMessage = nil
            overviewIsClosed = false
            retryCountdownSeconds = 0

            let enrolledCodes = loaded.activeEnrollments.map(\.courseClassCode)
            if !enrolledCodes.isEmpty,
               let fees = try? await endpoints.fetchRegistrationTuitionFees(courseClassCodes: enrolledCodes)
            {
                loaded = loaded.mergingFees(fees)
            }
            overview = loaded
        } catch let err as CourseRegistrationError {
            switch err {
            case let .notOpen(msg):
                overviewIsClosed = true
                overviewNoticeTitle = isVI ? "Chưa đến đợt đăng ký học phần" : "No Open Registration Window"
                overviewNoticeMessage = msg
            case let .rateLimited(msg, seconds):
                overviewIsClosed = false
                overviewNoticeTitle = isVI ? "Cổng đăng ký đang quá tải" : "Registration Server Busy"
                overviewNoticeMessage = msg
                startRateLimitCountdown(seconds: seconds)
            case let .unavailable(msg), let .rejected(msg), let .unauthorized(msg):
                overviewIsClosed = false
                overviewNoticeTitle = isVI ? "Cổng đăng ký học phần tạm đóng" : "Course Registration Unavailable"
                overviewNoticeMessage = msg
            }
        } catch {
            overviewIsClosed = false
            overviewNoticeTitle = isVI ? "Không tải được cổng đăng ký" : "Unable to Load Registration"
            overviewNoticeMessage = error.localizedDescription
        }
    }

    private func loadClassesIfNeeded(for course: RegistrableCourse, force: Bool) async {
        let key = course.courseKey.uppercased()
        if !force && (!classesForCourse(course).isEmpty) { return }
        isLoadingClasses = true
        classesErrorMessage = nil
        defer { isLoadingClasses = false }
        do {
            let classes = try await endpoints.fetchCourseClasses(courseKey: course.courseKey)
            fetchedClassesByCourseKey[key] = classes
        } catch let err as CourseRegistrationError {
            classesErrorMessage = err.localizedDescription
            if let secs = err.retryAfterSeconds {
                startRateLimitCountdown(seconds: secs)
            }
        } catch {
            classesErrorMessage = error.localizedDescription
        }
    }

    private func loadFrameworkProgram() async {
        isLoadingFramework = true
        frameworkErrorMessage = nil
        defer { isLoadingFramework = false }
        do {
            let fp = try await endpoints.fetchFrameworkProgram()
            frameworkProgram = fp
            if expandedFrameworkSemesters.isEmpty {
                if let currentNum = fp.currentCurriculumSemesterNumber,
                   let match = fp.semesters.first(where: { $0.semesterNumber == currentNum })
                {
                    expandedFrameworkSemesters.insert(match.id)
                } else if let first = fp.semesters.first {
                    expandedFrameworkSemesters.insert(first.id)
                }
            }
        } catch let err as CourseRegistrationError {
            frameworkErrorMessage = err.localizedDescription
            if let secs = err.retryAfterSeconds {
                startRateLimitCountdown(seconds: secs)
            }
        } catch {
            frameworkErrorMessage = error.localizedDescription
        }
    }

    private func execute(action: ConfirmationAction, reason: String?) async {
        guard let ov = overview else { return }
        isSubmittingMutation = true
        defer { isSubmittingMutation = false }

        do {
            switch action {
            case let .enroll(cls, regType, group):
                _ = try await endpoints.enroll(
                    semesterId: ov.semesterId,
                    courseClassId: cls.courseClassId,
                    registrationType: regType,
                    practiceGroup: group
                )
                toastBanner = (
                    isVI ? "Đăng ký thành công lớp \(cls.code)." : "Enrolled in \(cls.code).",
                    false
                )

            case let .transfer(cls, srcEnrollID, srcClassID, srcVersion, targetGroup):
                try await endpoints.transfer(
                    sourceEnrollmentId: srcEnrollID,
                    semesterId: ov.semesterId,
                    sourceCourseClassId: srcClassID,
                    targetCourseClassId: cls.courseClassId,
                    expectedVersion: srcVersion,
                    targetPracticeGroup: targetGroup,
                    reason: reason
                )
                toastBanner = (
                    isVI ? "Đã chuyển sang lớp \(cls.code)." : "Transferred to \(cls.code).",
                    false
                )

            case let .changePracticeGroup(cls, eid, version, targetGroup):
                try await endpoints.changePracticeGroup(
                    enrollmentId: eid,
                    semesterId: ov.semesterId,
                    courseClassId: cls.courseClassId,
                    expectedVersion: version,
                    targetPracticeGroup: targetGroup,
                    reason: reason
                )
                toastBanner = (
                    isVI ? "Đã đổi sang Nhóm thực hành \(targetGroup)." : "Switched to Lab Group \(targetGroup).",
                    false
                )

            case let .cancel(enrollment):
                try await endpoints.cancel(
                    enrollmentId: enrollment.enrollmentId,
                    semesterId: ov.semesterId,
                    courseClassId: enrollment.courseClassId,
                    expectedVersion: enrollment.version,
                    reason: reason
                )
                toastBanner = (
                    isVI ? "Đã hủy đăng ký lớp \(enrollment.courseClassCode)." : "Dropped \(enrollment.courseClassCode).",
                    false
                )
            }

            pendingAction = nil
            selectedCourse = nil
            previewClass = nil
            previewPracticeGroup = nil
            fetchedClassesByCourseKey.removeAll()
            await loadOverview()
        } catch let err as CourseRegistrationError {
            toastBanner = (err.localizedDescription, true)
            if let secs = err.retryAfterSeconds {
                startRateLimitCountdown(seconds: secs)
            }
        } catch {
            toastBanner = (error.localizedDescription, true)
        }
    }

    private func startRateLimitCountdown(seconds: Int) {
        retryCountdownSeconds = max(1, seconds)
        Task {
            while retryCountdownSeconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if retryCountdownSeconds > 0 {
                    retryCountdownSeconds -= 1
                }
            }
        }
    }

    static func formatVND(_ amount: Double) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = "."
        let num = nf.string(from: NSNumber(value: Int(round(amount)))) ?? "\(Int(round(amount)))"
        return "\(num) đ"
    }
}

// MARK: - Class Picker Sheet (Step 2: Choose Open Class & Practice Group)

private struct CourseClassPickerSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let course: RegistrableCourse
    let classes: [RegistrableCourseClass]
    let classNameByCode: [String: String]
    let studentClassName: String?
    let isLoading: Bool
    let errorMessage: String?
    let isSubmitting: Bool
    let language: AppLanguage
    @Binding var selectedPracticeGroups: [String: Int]
    let onRetry: () -> Void
    let onPreviewOnGrid: (RegistrableCourseClass, Int?) -> Void
    let onRequestEnroll: (RegistrableCourseClass, CourseRegistrationType, Int?) -> Void
    let onRequestTransfer: (RegistrableCourseClass, Int?) -> Void
    let onRequestChangePracticeGroup: (RegistrableCourseClass, Int) -> Void
    let onFocusRoom: (String) -> Void

    @State private var onlyEligible = false
    @State private var searchText = ""
    @State private var dayFilter: Int? = nil

    private var isVI: Bool { language == .vi }

    private var filteredClasses: [RegistrableCourseClass] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return classes.filter { cls in
            if onlyEligible && !cls.isActionable { return false }
            if let dayFilter, !cls.scheduleSummary.contains(where: { $0.dayOfWeek == dayFilter }) {
                return false
            }
            guard !q.isEmpty else { return true }
            let slotsText = cls.scheduleSummary.map {
                "\($0.roomName ?? "") \($0.lecturerName ?? "") \($0.buildingName ?? "")"
            }.joined(separator: " ")
            return "\(cls.code) \(cls.expectedClasses ?? "") \(slotsText)".lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    // Header summary
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(course.displayCode)
                                .font(.caption.monospaced().weight(.bold))
                                .foregroundStyle(palette.accentBlue)
                            Text("· \(course.credits) TC")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryInk)
                        }
                        Text(course.courseName)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(palette.primaryInk)
                    }

                    // Search + Eligible toggle
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(palette.tertiaryInk)
                            TextField(
                                isVI ? "Tìm mã lớp, phòng, GV..." : "Search class, room, lecturer...",
                                text: $searchText
                            )
                            .font(.subheadline)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(palette.surface, in: .rect(cornerRadius: 12))

                        Button {
                            onlyEligible.toggle()
                        } label: {
                            Text(isVI ? "Đủ ĐK" : "Eligible")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(onlyEligible ? palette.canvas : palette.primaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(onlyEligible ? palette.accentBlue : palette.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    // Day filter ribbon
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            dayChip(nil, title: isVI ? "Mọi thứ" : "Any")
                            ForEach(2...8, id: \.self) { d in
                                dayChip(d, title: CourseScheduleConflict.shortDayLabel(d, language: language))
                            }
                        }
                    }

                    if isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, VAUSpacing.xl)
                    } else if let errorMessage {
                        VAUErrorRetryView(
                            title: isVI ? "Không tải được danh sách lớp" : "Couldn't load classes",
                            message: errorMessage,
                            retryTitle: isVI ? "Thử lại" : "Retry",
                            onRetry: onRetry
                        )
                    } else if filteredClasses.isEmpty {
                        ObsidianCard {
                            Text(isVI ? "Không có lớp học phần nào mở phù hợp bộ lọc." : "No matching open classes.")
                                .font(.subheadline)
                                .foregroundStyle(palette.secondaryInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, VAUSpacing.md)
                        }
                    } else {
                        ForEach(filteredClasses) { cls in
                            classCard(cls)
                        }
                    }
                }
                .padding(VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.sm)
            }
            .background(palette.canvas)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isVI ? "Đóng" : "Close") { dismiss() }
                }
            }
        }
    }

    private func dayChip(_ day: Int?, title: String) -> some View {
        let active = dayFilter == day
        return Button { dayFilter = day } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? palette.primaryInk : palette.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func classCard(_ cls: RegistrableCourseClass) -> some View {
        let selectedGroupNum = selectedPracticeGroups[cls.courseClassId]
            ?? cls.activePracticeGroup
            ?? cls.practiceGroups.first(where: { $0.canEnroll || $0.canTransfer || $0.canChangePracticeGroup })?.groupNumber
            ?? cls.practiceGroups.first?.groupNumber
        let selectedGroup = cls.practiceGroups.first(where: { $0.groupNumber == selectedGroupNum })

        let canEnrollNow = cls.practiceGroups.isEmpty ? cls.canEnroll : (selectedGroup?.canEnroll ?? false)
        let isTransferCandidate = !cls.isRegistered && cls.transferFromEnrollmentId != nil && cls.transferFromCourseClassId != nil
        let canTransferNow = isTransferCandidate && (cls.practiceGroups.isEmpty ? cls.canTransfer : (selectedGroup?.canTransfer ?? false))
        let canChangeGroupNow = cls.isRegistered
            && cls.canChangePracticeGroup
            && selectedGroup?.canChangePracticeGroup == true
            && selectedGroupNum != cls.activePracticeGroup

        let conflicts = (selectedGroup?.scheduleConflicts ?? []) + cls.scheduleConflicts
        let matchesClass = studentClassName.map { cls.expectedClasses?.localizedCaseInsensitiveContains($0) == true } ?? false

        return ObsidianCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text(cls.code)
                        .font(.subheadline.monospaced().weight(.bold))
                        .foregroundStyle(palette.primaryInk)
                    if matchesClass {
                        StatusPill(isVI ? "Đúng lớp" : "Your Class", tone: .blue)
                    }
                    if cls.isRegistered {
                        StatusPill(isVI ? "Đang học" : "Enrolled", tone: .success)
                    }
                    Spacer()
                    if let maxS = cls.maxStudents, let rem = cls.seatsRemaining {
                        StatusPill(
                            rem <= 0 ? (isVI ? "Hết chỗ" : "Full") : (isVI ? "Còn \(rem)/\(maxS)" : "\(rem)/\(maxS) left"),
                            tone: rem <= 0 ? .danger : (rem <= 5 ? .warning : .success)
                        )
                    }
                }

                if let expected = cls.expectedClasses, !expected.isEmpty {
                    Text("\(isVI ? "Lớp dự kiến" : "Expected"): \(expected)")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryInk)
                }

                // Schedule summary slots
                if !cls.scheduleSummary.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(cls.effectiveSlots(for: selectedGroupNum)) { slot in
                            HStack(spacing: 6) {
                                Text(CourseScheduleConflict.shortDayLabel(slot.dayOfWeek, language: language))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(palette.accentBlue)
                                Text("T\(slot.startPeriod)–\(slot.endPeriod)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(palette.primaryInk)
                                if let room = slot.displayRoomCode ?? slot.roomName, !room.isEmpty {
                                    Text("· \(room)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(palette.secondaryInk)
                                }
                                if let lec = slot.lecturerName, !lec.isEmpty {
                                    Text("· \(lec)")
                                        .font(.caption)
                                        .foregroundStyle(palette.tertiaryInk)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.elevatedSurface.opacity(0.6), in: .rect(cornerRadius: 10))
                }

                // Practice group selector
                if !cls.practiceGroups.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(isVI ? "Chọn nhóm thực hành:" : "Practice Group:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryInk)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                            ForEach(cls.practiceGroups) { g in
                                let picked = g.groupNumber == selectedGroupNum
                                let isCurrent = g.groupNumber == cls.activePracticeGroup
                                Button {
                                    selectedPracticeGroups[cls.courseClassId] = g.groupNumber
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text("\(isVI ? "Nhóm TH" : "Lab") \(g.groupNumber)\(isCurrent ? " ✓" : "")")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(picked ? palette.accentBlue : palette.primaryInk)
                                            Spacer()
                                            if let rem = g.seatsRemaining, let maxS = g.maxStudents {
                                                Text("\(rem)/\(maxS)")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(rem <= 0 ? palette.danger : palette.secondaryInk)
                                            }
                                        }
                                        if !g.scheduleConflicts.isEmpty {
                                            Text(isVI ? "Trùng tiết" : "Conflict")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(palette.danger)
                                        }
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        picked ? palette.accentBlue.opacity(palette.isDark ? 0.18 : 0.10) : palette.elevatedSurface,
                                        in: .rect(cornerRadius: 10)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(picked ? palette.accentBlue : palette.hairline, lineWidth: picked ? 1.25 : 0.5)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Conflicts & Prerequisites warnings
                if !conflicts.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(conflicts) { c in
                            Label(c.displaySummary(classNameByCode: classNameByCode, language: language), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(palette.danger)
                        }
                    }
                }

                // Action buttons row: Preview on Grid + Enroll/Transfer/Change Lab Group
                HStack(spacing: 8) {
                    Button {
                        onPreviewOnGrid(cls, selectedGroupNum)
                    } label: {
                        Label(isVI ? "Xem lưới tuần" : "Preview Grid", systemImage: "square.grid.3x3")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(palette.elevatedSurface, in: Capsule())
                    }
                    .buttonStyle(.obsidianPressable)

                    Spacer(minLength: 4)

                    if canChangeGroupNow, let targetG = selectedGroupNum {
                        Button {
                            onRequestChangePracticeGroup(cls, targetG)
                        } label: {
                            Text(isVI ? "Đổi nhóm TH \(targetG)" : "Switch Lab \(targetG)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(palette.accentBlue, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(isSubmitting)
                    } else if canTransferNow {
                        Button {
                            onRequestTransfer(cls, selectedGroupNum)
                        } label: {
                            Text(isVI ? "Chuyển lớp này" : "Transfer Here")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(palette.accentCopper, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(isSubmitting)
                    } else if canEnrollNow {
                        Button {
                            onRequestEnroll(cls, cls.eligibleRegistrationType ?? course.eligibleRegistrationType, selectedGroupNum)
                        } label: {
                            Text(isVI ? "Đăng ký lớp này" : "Enroll")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(palette.accentBlue, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(isSubmitting)
                    }
                }
            }
        }
    }
}

// MARK: - Confirmation Sheet (Enroll / Transfer / Change Practice Group / Cancel)

private struct CourseRegistrationConfirmSheet: View {
    @Environment(\.vauPalette) private var palette

    let action: CourseRegistrationView.ConfirmationAction
    let registeredCredits: Int
    let maximumCredits: Int?
    let isSubmitting: Bool
    let language: AppLanguage
    let onCancel: () -> Void
    let onConfirm: (String?) -> Void

    @State private var reason = ""
    private var isVI: Bool { language == .vi }

    private var quickReasons: [String] {
        switch action {
        case .enroll: return []
        case .transfer:
            return [
                "Đổi khung giờ học phù hợp",
                "Tránh lịch bận cá nhân",
                "Đổi cơ sở / phòng học thuận tiện",
            ]
        case .changePracticeGroup:
            return [
                "Đổi khung giờ thực hành phù hợp",
                "Tránh trùng lịch cá nhân",
            ]
        case .cancel:
            return [
                "Đổi sang học phần khác phù hợp hơn",
                "Điều chỉnh tổng số tín chỉ học kỳ",
                "Trùng lịch cá nhân",
            ]
        }
    }

    private var titleText: String {
        switch action {
        case .enroll: return isVI ? "Xác nhận đăng ký học phần" : "Confirm Enrollment"
        case .transfer: return isVI ? "Xác nhận chuyển lớp" : "Confirm Class Transfer"
        case .changePracticeGroup: return isVI ? "Xác nhận đổi nhóm thực hành" : "Confirm Lab Group Change"
        case .cancel: return isVI ? "Xác nhận hủy đăng ký" : "Confirm Drop Class"
        }
    }

    private var detailText: String {
        switch action {
        case let .enroll(cls, regType, pg):
            let pgText = pg.map { " · \(isVI ? "Nhóm TH" : "Lab") \($0)" } ?? ""
            let nextTotal = registeredCredits + cls.credits
            let limitText = maximumCredits.map { "/\($0)" } ?? ""
            return "\(cls.displayTitle) (\(cls.code)\(pgText)) · \(regType.label(language: language)) · \(isVI ? "Tổng TC sau ĐK" : "Total credits"): \(nextTotal)\(limitText) TC"
        case let .transfer(cls, _, _, _, pg):
            let pgText = pg.map { " · \(isVI ? "Nhóm TH" : "Lab") \($0)" } ?? ""
            return "\(isVI ? "Chuyển sang lớp" : "Transfer to") \(cls.displayTitle) (\(cls.code)\(pgText))"
        case let .changePracticeGroup(cls, _, _, targetGroup):
            return "\(cls.displayTitle) (\(cls.code)) → \(isVI ? "Nhóm thực hành" : "Lab Group") \(targetGroup)"
        case let .cancel(enrollment):
            let nextTotal = max(0, registeredCredits - enrollment.credits)
            return "\(enrollment.displayTitle) (\(enrollment.courseClassCode)) · \(isVI ? "Tổng TC còn lại" : "Remaining credits"): \(nextTotal) TC"
        }
    }

    private var isDestructive: Bool {
        if case .cancel = action { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                Text(detailText)
                    .font(.subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                if !quickReasons.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isVI ? "Lý do (tùy chọn, tối đa 200 ký tự)" : "Reason (optional, max 200 chars)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryInk)
                        TextField(isVI ? "Nhập lý do..." : "Enter reason...", text: $reason)
                            .font(.subheadline)
                            .padding(10)
                            .background(palette.surface, in: .rect(cornerRadius: 12))

                        FlowQuickReasonChips(options: quickReasons) { chosen in
                            reason = chosen
                        }
                    }
                }

                Spacer(minLength: 8)

                Button {
                    onConfirm(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : reason)
                } label: {
                    HStack {
                        if isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Text(titleText)
                                .font(.subheadline.weight(.bold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(isDestructive ? palette.danger : palette.accentBlue, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isSubmitting || reason.count > 200)
            }
            .padding(VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .background(palette.canvas)
            .navigationTitle(titleText)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isVI ? "Hủy" : "Cancel", action: onCancel)
                        .disabled(isSubmitting)
                }
            }
        }
    }
}

private struct FlowQuickReasonChips: View {
    @Environment(\.vauPalette) private var palette
    let options: [String]
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(options, id: \.self) { opt in
                Button { onSelect(opt) } label: {
                    Text(opt)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.surface, in: Capsule())
                        .overlay(Capsule().stroke(palette.hairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
