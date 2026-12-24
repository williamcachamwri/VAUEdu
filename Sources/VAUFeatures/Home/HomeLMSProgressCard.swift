import SwiftUI
import VAUCore
import VAUDesignSystem

struct HomeLMSProgressCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var metricSize: CGFloat = 32

    let feed: LMSFeed
    let language: AppLanguage
    let visible: Bool
    var transition: Namespace.ID? = nil
    let onOpenHub: () -> Void
    let onOpenHubTarget: (LMSHubTab, String?) -> Void
    let onOpenCourse: (String) -> Void

    @State private var tapTick = 0
    @State private var activeReminderDeadline: LMSDeadlineItem?

    private var isVI: Bool { language == .vi }

    var body: some View {
        let summary = feed.progressSummary
        let unreadTotal = (summary?.unreadMessagesCount ?? 0) + (summary?.unreadNotificationsCount ?? 0)

        let card = VStack(alignment: .leading, spacing: 12) {
            Button {
                tapTick += 1
                onOpenHub()
            } label: {
                VStack(alignment: .leading, spacing: 11) {
                    headerRow(summary: summary, unreadTotal: unreadTotal)
                    progressReadout(summary: summary)
                    LMSRunwayProgress(
                        fraction: visible ? (summary?.overallFraction ?? 0) : 0,
                        accent: progressColor(for: summary)
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable(scale: 0.988))

            if let summary, summary.totalTasks > 0 {
                submissionBreakdownRow(summary)
            }

            if let deadlines = summary?.upcomingDeadlines, !deadlines.isEmpty {
                ObsidianDivider()
                upcomingDeadlinesBlock(Array(deadlines.prefix(3)))
            } else if let summary {
                statusFallbackLine(summary)
            }

            if summary != nil {
                ObsidianDivider()
                lmsQuickUtilitiesBar(summary: summary)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 15)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .vauSensoryFeedback(trigger: tapTick, style: .selection)
        .task(id: ObjectIdentifier(feed)) {
            _ = await feed.load(force: false)
        }
        .sheet(item: $activeReminderDeadline) { deadline in
            NavigationStack {
                LMSDeadlineReminderSheet(
                    item: deadline,
                    feed: feed,
                    language: language
                )
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }

        #if os(iOS)
        if let transition, !reduceMotion {
            card.matchedTransitionSource(
                id: AppRoute.webPortal(.lms(courseID: nil)),
                in: transition
            ) { source in
                source.clipShape(.rect(cornerRadius: 22))
            }
        } else {
            card
        }
        #else
        card
        #endif
    }

    private func headerRow(summary: LMSProgressSummary?, unreadTotal: Int) -> some View {
        HStack(spacing: 7) {
            VAUIcon("graduationcap")
                .symbolVariant(.fill)
                .font(.body)
                .frame(width: 22, height: 22)
                .foregroundStyle(palette.accentBlue)

            Text(L10n.string("lms.home_title", language: language))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)

            if let term = summary?.activeSemesterLabel, !term.isEmpty {
                Text(term)
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(palette.subtleBlueFill, in: Capsule())
            }

            Spacer(minLength: 4)

            if unreadTotal > 0 {
                Circle()
                    .fill(palette.accentCopper)
                    .frame(width: 7, height: 7)
            }

            if feed.isLoading && summary == nil {
                ProgressView()
                    .controlSize(.mini)
            } else {
                VAUIcon.disclosure
            }
        }
    }

    private func progressReadout(summary: LMSProgressSummary?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            if let summary {
                Text(visible ? "\(summary.percentageInt)%" : "—")
                    .font(.system(size: min(metricSize, 52), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .tracking(-1)
                    .foregroundStyle(palette.primaryInk)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .animation(reduceMotion ? nil : VAUAnimation.smooth, value: visible ? summary.percentageInt : -1)

                Text(
                    isVI
                        ? "\(summary.completedTasks)/\(summary.totalTasks) nhiệm vụ"
                        : "\(summary.completedTasks)/\(summary.totalTasks) tasks"
                )
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                Text(
                    isVI
                        ? "\(summary.activeCoursesCount) môn kỳ này"
                        : "\(summary.activeCoursesCount) this term"
                )
                .vauTextStyle(.code)
                .foregroundStyle(palette.tertiaryInk)
                .lineLimit(1)
            } else {
                Text("—")
                    .font(.system(size: min(metricSize, 52), weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.secondaryInk)
                Text(
                    feed.failed
                        ? (isVI ? "Chạm để thử kết nối lại" : "Tap to retry LMS")
                        : L10n.string("lms.home_empty", language: language)
                )
                .font(.subheadline)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(2)
            }
        }
    }

    private func submissionBreakdownRow(_ summary: LMSProgressSummary) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                breakdownChip(
                    icon: "checkmark.circle.fill",
                    label: isVI ? "Đã nộp" : "Submitted",
                    count: summary.submittedOnTimeCount,
                    tint: palette.success
                ) {
                    tapTick += 1
                    onOpenHubTarget(.tasks, "submittedOnTime")
                }

                if summary.submittedLateCount > 0 {
                    breakdownChip(
                        icon: "clock.badge.exclamationmark",
                        label: isVI ? "Nộp trễ" : "Late",
                        count: summary.submittedLateCount,
                        tint: palette.warning
                    ) {
                        tapTick += 1
                        onOpenHubTarget(.tasks, "submittedLate")
                    }
                }

                breakdownChip(
                    icon: "tray.full",
                    label: isVI ? "Chưa nộp" : "Pending",
                    count: summary.pendingTasks,
                    tint: summary.overdueTasks > 0 ? palette.danger : palette.accentBlue
                ) {
                    tapTick += 1
                    onOpenHubTarget(.tasks, "pending")
                }
            }
        }
    }

    private func breakdownChip(
        icon: String,
        label: String,
        count: Int,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.secondaryInk)
                Text("\(count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(palette.elevatedSurface, in: Capsule())
        }
        .buttonStyle(.obsidianPressable)
    }

    private func upcomingDeadlinesBlock(_ items: [LMSDeadlineItem]) -> some View {
        let now = Date()
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.string("lms.home_deadlines_title", language: language))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryInk)
                Spacer()
                Button {
                    tapTick += 1
                    onOpenHubTarget(.tasks, "pending")
                } label: {
                    Text(isVI ? "Tất cả" : "All")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentBlue)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 6) {
                ForEach(items) { item in
                    let isOverdue = item.isOverdue(at: now)
                    HStack(spacing: 10) {
                        Button {
                            tapTick += 1
                            if let code = item.courseCode {
                                onOpenCourse(code)
                            } else if let cid = item.courseID {
                                onOpenCourse("\(cid)")
                            } else {
                                onOpenHubTarget(.tasks, "pending")
                            }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: item.kind.symbolName)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(isOverdue ? palette.danger : palette.accentCopper)
                                    .frame(width: 24, height: 24)
                                    .background(
                                        (isOverdue ? palette.danger : palette.accentCopper).opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(palette.primaryInk)
                                        .lineLimit(1)
                                    HStack(spacing: 5) {
                                        if !item.courseName.isEmpty {
                                            Text(item.courseName)
                                                .lineLimit(1)
                                            Text("·")
                                        }
                                        Text(item.countdownLabel(at: now, language: language))
                                            .foregroundStyle(isOverdue ? palette.danger : palette.accentCopper)
                                            .lineLimit(1)
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryInk)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        LMSReminderBellButton(
                            config: feed.reminderConfig(for: item.id),
                            language: language,
                            compact: true
                        ) {
                            tapTick += 1
                            activeReminderDeadline = item
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private func statusFallbackLine(_ summary: LMSProgressSummary) -> some View {
        if summary.pendingTasks == 0 && summary.totalCourses > 0 {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(palette.success)
                Text(
                    isVI
                        ? "Không có hạn nộp tồn đọng trên \(summary.totalCourses) khóa học"
                        : "No pending deadlines across \(summary.totalCourses) courses"
                )
                .font(.footnote)
                .foregroundStyle(palette.success)
                .lineLimit(1)
            }
        }
    }

    private func lmsQuickUtilitiesBar(summary: LMSProgressSummary?) -> some View {
        let unread = (summary?.unreadMessagesCount ?? 0) + (summary?.unreadNotificationsCount ?? 0)
        return HStack(spacing: 6) {
            quickUtilityButton(
                symbol: "checklist",
                label: isVI ? "Nhiệm vụ" : "Tasks",
                badgeCount: summary?.pendingTasks ?? 0,
                accent: palette.accentBlue
            ) {
                tapTick += 1
                onOpenHubTarget(.tasks, "pending")
            }

            quickUtilityButton(
                symbol: "doc.text",
                label: isVI ? "Tệp đã nộp" : "Files",
                badgeCount: summary?.submittedFilesCount ?? 0,
                accent: palette.success
            ) {
                tapTick += 1
                onOpenHubTarget(.tasks, "submittedOnTime")
            }

            quickUtilityButton(
                symbol: "chart.bar",
                label: isVI ? "Điểm LMS" : "Grades",
                badgeCount: 0,
                accent: palette.accentBlue
            ) {
                tapTick += 1
                onOpenHubTarget(.grades, nil)
            }

            quickUtilityButton(
                symbol: "bubble.left.and.bubble.right",
                label: isVI ? "Tin nhắn" : "Inbox",
                badgeCount: unread,
                accent: unread > 0 ? palette.accentCopper : palette.secondaryInk
            ) {
                tapTick += 1
                onOpenHubTarget(.messages, nil)
            }
        }
    }

    private func quickUtilityButton(
        symbol: String,
        label: String,
        badgeCount: Int,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 24, height: 22)

                    if badgeCount > 0 {
                        Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                            .font(.system(size: 9, weight: .bold).monospacedDigit())
                            .foregroundStyle(palette.onAccent)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(accent, in: Capsule())
                            .offset(x: 11, y: -5)
                    }
                }
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.obsidianPressable)
    }

    private func progressColor(for summary: LMSProgressSummary?) -> Color {
        guard let summary else { return palette.accentBlue }
        if summary.overallFraction >= 0.85 { return palette.success }
        if summary.overdueTasks > 0 && summary.overallFraction < 0.5 { return palette.accentCopper }
        return palette.accentBlue
    }
}

// MARK: - Home LMS Courses Section (Current Semester Default + Semester Picker)

struct HomeLMSCoursesSection: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let feed: LMSFeed
    let language: AppLanguage
    let onOpenCourse: (String) -> Void
    let onOpenAll: () -> Void

    /// `nil` means "follow current active semester"; `allSentinel` shows every semester.
    private static let allSentinel = "__all__"
    @State private var selectedSemesterChoice: String?
    @State private var tapTick = 0

    private var isVI: Bool { language == .vi }

    var body: some View {
        if let overview = feed.overview, !overview.courses.isEmpty {
            let semesters = overview.semesterTags
            let defaultSemester = overview.currentSemesterTag
            let effectiveTag: String? = if selectedSemesterChoice == Self.allSentinel {
                nil
            } else {
                selectedSemesterChoice ?? defaultSemester
            }
            let displayedCourses = overview.courses(inSemester: effectiveTag)
            let pickerLabel: String = if selectedSemesterChoice == Self.allSentinel {
                isVI ? "Tất cả HK" : "All Terms"
            } else {
                effectiveTag ?? (isVI ? "Tất cả HK" : "All Terms")
            }

            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .center, spacing: VAUSpacing.xs) {
                    Text(L10n.string("lms.home_courses_title", language: language))
                        .vauTextStyle(.title)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)

                    Spacer(minLength: VAUSpacing.xs)

                    if !semesters.isEmpty {
                        Menu {
                            ForEach(semesters, id: \.self) { tag in
                                Button {
                                    tapTick += 1
                                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                        selectedSemesterChoice = tag
                                    }
                                } label: {
                                    HStack {
                                        Text(tag)
                                        if effectiveTag == tag {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            Divider()
                            Button {
                                tapTick += 1
                                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                    selectedSemesterChoice = Self.allSentinel
                                }
                            } label: {
                                HStack {
                                    Text(isVI ? "Tất cả học kỳ (\(overview.courses.count))" : "All Semesters (\(overview.courses.count))")
                                    if selectedSemesterChoice == Self.allSentinel {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(pickerLabel)
                                    .font(.footnote.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(palette.accentBlue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.subtleBlueFill, in: Capsule())
                        }
                    }

                    Button {
                        tapTick += 1
                        onOpenAll()
                    } label: {
                        Text(L10n.string("home.view_all", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    .buttonStyle(.plain)
                }

                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(displayedCourses.enumerated()), id: \.element.id) { idx, course in
                            if idx > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            courseRow(course)
                        }
                    }
                }
            }
            .vauSensoryFeedback(trigger: tapTick, style: .selection)
        }
    }

    private func courseRow(_ course: LMSCourse) -> some View {
        let progress = course.progressFraction
        return Button {
            tapTick += 1
            onOpenCourse(course.courseCode ?? "\(course.id)")
        } label: {
            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if course.isFavourite {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundStyle(palette.accentCopper)
                        }
                        Text(course.cleanTitle)
                            .vauTextStyle(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }

                    HStack(spacing: 6) {
                        if let code = course.courseCode {
                            Text(code)
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        if course.totalAssessments > 0 {
                            Text("·")
                                .foregroundStyle(palette.tertiaryInk)
                            Text(
                                isVI
                                    ? "\(course.completedAssessments)/\(course.totalAssessments) bài"
                                    : "\(course.completedAssessments)/\(course.totalAssessments) done"
                            )
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(
                                course.pendingAssessments == 0 ? palette.success : palette.accentBlue
                            )
                            if course.assignmentSubmittedLate > 0 {
                                Text("·")
                                    .foregroundStyle(palette.tertiaryInk)
                                Text(isVI ? "\(course.assignmentSubmittedLate) trễ" : "\(course.assignmentSubmittedLate) late")
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.warning)
                            }
                        } else if let tag = course.semesterTag, selectedSemesterChoice == Self.allSentinel {
                            Text("· \(tag)")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if course.totalAssessments > 0 {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(Int((progress * 100).rounded()))%")
                            .vauTextStyle(.code)
                            .foregroundStyle(progress >= 1 ? palette.success : palette.secondaryInk)
                        Capsule()
                            .fill(palette.elevatedSurface)
                            .frame(width: 44, height: 4)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(progress >= 1 ? palette.success : palette.accentBlue)
                                    .frame(width: max(4, 44 * progress), height: 4)
                            }
                    }
                }

                VAUIcon.disclosure
            }
            .padding(VAUSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
    }
}

private struct LMSRunwayProgress: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let fraction: Double
    let accent: Color

    var body: some View {
        let progress = min(1, max(0, fraction))
        RunwayScale()
            .foregroundStyle(palette.tertiaryInk.opacity(0.38))
            .overlay {
                RunwayScale()
                    .foregroundStyle(accent)
                    .mask { Rectangle().scaleEffect(x: progress, anchor: .leading) }
            }
            .overlay {
                GeometryReader { proxy in
                    Capsule()
                        .fill(accent)
                        .frame(width: 3, height: 16)
                        .offset(x: (proxy.size.width - 3) * progress, y: -3)
                        .opacity(progress > 0 ? 1 : 0)
                }
            }
            .frame(height: 10)
            .padding(.vertical, 2)
            .animation(reduceMotion ? nil : .smooth(duration: 0.68), value: progress)
            .accessibilityHidden(true)
    }
}
