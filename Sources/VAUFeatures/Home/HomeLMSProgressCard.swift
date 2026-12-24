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

    private var isVI: Bool { language == .vi }

    var body: some View {
        let summary = feed.progressSummary
        let unreadTotal = (summary?.unreadMessagesCount ?? 0) + (summary?.unreadNotificationsCount ?? 0)

        let card = VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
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
                    inlineTelemetryStrip(summary)
                }
            }
            .padding(.top, 15)
            .padding(.bottom, 13)
            .padding(.horizontal, 16)

            if let summary {
                deadlinesBand(summary)
                ObsidianDivider()
                lmsQuickBar(summary: summary)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .vauSensoryFeedback(trigger: tapTick, style: .selection)
        .task(id: ObjectIdentifier(feed)) {
            _ = await feed.load(force: false)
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

    /// Clean, typographic inline counters (no nested pill clutter).
    private func inlineTelemetryStrip(_ summary: LMSProgressSummary) -> some View {
        HStack(spacing: 14) {
            telemetryStat(
                dotColor: palette.success,
                count: summary.submittedOnTimeCount,
                label: isVI ? "Đã nộp" : "Submitted"
            ) {
                tapTick += 1
                onOpenHubTarget(.tasks, "submittedOnTime")
            }

            if summary.submittedLateCount > 0 {
                telemetryStat(
                    dotColor: palette.warning,
                    count: summary.submittedLateCount,
                    label: isVI ? "Nộp trễ" : "Late"
                ) {
                    tapTick += 1
                    onOpenHubTarget(.tasks, "submittedLate")
                }
            }

            telemetryStat(
                dotColor: summary.overdueTasks > 0 ? palette.danger : palette.accentBlue,
                count: summary.pendingTasks,
                label: isVI ? "Chưa nộp" : "Pending"
            ) {
                tapTick += 1
                onOpenHubTarget(.tasks, "pending")
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    private func telemetryStat(
        dotColor: Color,
        count: Int,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text("\(count)")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Flat, hairline-divided deadline rows matching Obsidian & Flight HIG (no nested boxes or bell icons).
    @ViewBuilder
    private func deadlinesBand(_ summary: LMSProgressSummary) -> some View {
        let now = Date()
        let deadlines = Array(summary.upcomingDeadlines.prefix(3))

        if !deadlines.isEmpty {
            ObsidianDivider()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.string("lms.home_deadlines_title", language: language))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.secondaryInk)
                    Spacer()
                    Button {
                        tapTick += 1
                        onOpenHubTarget(.tasks, "pending")
                    } label: {
                        Text(L10n.string("home.view_all", language: language))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(palette.accentBlue)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 11)
                .padding(.bottom, 6)

                ForEach(Array(deadlines.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 {
                        ObsidianDivider(inset: 28)
                    }
                    deadlineRow(item, now: now)
                }
            }
        } else if summary.totalCourses > 0 {
            ObsidianDivider()
            HStack(spacing: 8) {
                Circle()
                    .fill(palette.success)
                    .frame(width: 6, height: 6)
                Text(
                    isVI
                        ? "Không có bài tập hay trắc nghiệm sắp đến hạn"
                        : "No upcoming assignment or quiz deadlines"
                )
                .font(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
    }

    private func deadlineRow(_ item: LMSDeadlineItem, now: Date) -> some View {
        let isOverdue = item.isOverdue(at: now)
        let accent = isOverdue ? palette.danger : palette.accentCopper

        return Button {
            tapTick += 1
            if let code = item.courseCode {
                onOpenCourse(code)
            } else if let cid = item.courseID {
                onOpenCourse("\(cid)")
            } else {
                onOpenHubTarget(.tasks, "pending")
            }
        } label: {
            HStack(alignment: .center, spacing: 11) {
                Capsule()
                    .fill(accent)
                    .frame(width: 3, height: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(item.courseName.isEmpty ? item.kind.label(language: language) : item.courseName)
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(item.countdownLabel(at: now, language: language))
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(accent)
                        .lineLimit(1)
                    Text(shortDueClock(item.dueDate))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)

                VAUIcon.disclosure
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable(scale: 0.992))
    }

    /// Minimal hairline-separated 4-column utility strip matching `PersonalLinks` shortcuts.
    private func lmsQuickBar(summary: LMSProgressSummary) -> some View {
        let unread = summary.unreadMessagesCount + summary.unreadNotificationsCount
        return HStack(spacing: 0) {
            quickSegment(
                symbol: "checklist",
                title: isVI ? "Nhiệm vụ" : "Tasks",
                count: summary.pendingTasks > 0 ? summary.pendingTasks : nil,
                showDot: false
            ) {
                tapTick += 1
                onOpenHubTarget(.tasks, "pending")
            }

            ObsidianDivider(axis: .vertical).frame(height: 24)

            quickSegment(
                symbol: "doc.text",
                title: isVI ? "Tệp nộp" : "Files",
                count: summary.submittedFilesCount > 0 ? summary.submittedFilesCount : nil,
                showDot: false
            ) {
                tapTick += 1
                onOpenHubTarget(.tasks, "submittedOnTime")
            }

            ObsidianDivider(axis: .vertical).frame(height: 24)

            quickSegment(
                symbol: "chart.bar",
                title: isVI ? "Điểm" : "Grades",
                count: nil,
                showDot: false
            ) {
                tapTick += 1
                onOpenHubTarget(.grades, nil)
            }

            ObsidianDivider(axis: .vertical).frame(height: 24)

            quickSegment(
                symbol: "bubble.left.and.bubble.right",
                title: isVI ? "Tin nhắn" : "Inbox",
                count: unread > 0 ? unread : nil,
                showDot: unread > 0
            ) {
                tapTick += 1
                onOpenHubTarget(.messages, nil)
            }
        }
        .padding(.vertical, 4)
    }

    private func quickSegment(
        symbol: String,
        title: String,
        count: Int?,
        showDot: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    VAUIcon(symbol)
                        .font(.subheadline)
                        .foregroundStyle(showDot ? palette.accentCopper : palette.accentBlue)
                    if let count {
                        Text("\(count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(showDot ? palette.accentCopper : palette.secondaryInk)
                    }
                }
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
    }

    private func shortDueClock(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: isVI ? "vi_VN" : "en_US")
        df.dateFormat = "HH:mm · dd/MM"
        return df.string(from: date)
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
