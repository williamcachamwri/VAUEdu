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
    let onOpenCourse: (String) -> Void

    @State private var tapTick = 0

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
                    statusStrip(summary: summary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable(scale: 0.988))

            if let highlights = summary?.highlightCourses, !highlights.isEmpty {
                ObsidianDivider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(highlights) { course in
                            Button {
                                tapTick += 1
                                onOpenCourse(course.courseCode ?? "\(course.id)")
                            } label: {
                                courseChip(course)
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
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
                        ? "\(summary.activeCoursesCount) môn học kỳ"
                        : "\(summary.activeCoursesCount) active"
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

    @ViewBuilder
    private func statusStrip(summary: LMSProgressSummary?) -> some View {
        if let summary {
            if let next = summary.nextEvent {
                HStack(spacing: 6) {
                    VAUIcon(next.moduleName == "attendance" ? "checkmark.circle" : "clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentCopper)
                    Text(
                        nextEventLine(next)
                    )
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
            } else if summary.pendingTasks > 0 {
                HStack(spacing: 6) {
                    VAUIcon("tray.full")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(summary.overdueTasks > 0 ? palette.warning : palette.accentBlue)
                    Text(
                        isVI
                            ? "\(summary.pendingTasks) bài tập & kiểm tra cần hoàn thành · \(summary.totalCourses) lớp học phần"
                            : "\(summary.pendingTasks) pending items across \(summary.totalCourses) courses"
                    )
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
            } else if summary.totalCourses > 0 {
                Text(
                    isVI
                        ? "Đã hoàn thành toàn bộ bài tập trên \(summary.totalCourses) khóa học"
                        : "All LMS tasks completed across \(summary.totalCourses) courses"
                )
                .font(.footnote)
                .foregroundStyle(palette.success)
                .lineLimit(1)
            }
        }
    }

    private func courseChip(_ course: LMSCourse) -> some View {
        HStack(spacing: 6) {
            Text(course.cleanTitle)
                .font(.footnote.weight(.medium))
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)

            if course.totalAssessments > 0 {
                Text("\(course.completedAssessments)/\(course.totalAssessments)")
                    .vauTextStyle(.code)
                    .foregroundStyle(
                        course.pendingAssessments == 0 ? palette.success : palette.accentBlue
                    )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(palette.elevatedSurface, in: Capsule())
    }

    private func progressColor(for summary: LMSProgressSummary?) -> Color {
        guard let summary else { return palette.accentBlue }
        if summary.overallFraction >= 0.85 { return palette.success }
        if summary.overdueTasks > 0 && summary.overallFraction < 0.5 { return palette.accentCopper }
        return palette.accentBlue
    }

    private func nextEventLine(_ event: LMSCalendarEvent) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: isVI ? "vi_VN" : "en_US")
        df.dateFormat = "HH:mm dd/MM"
        let cleanCourse = event.courseName.map { raw in
            LMSCourse(id: 0, shortName: raw, fullName: raw).cleanTitle
        }
        let parts = [event.name, cleanCourse, df.string(from: event.startDate)]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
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
