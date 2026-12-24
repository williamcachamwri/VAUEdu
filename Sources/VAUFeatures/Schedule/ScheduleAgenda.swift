import SwiftUI
import VAUCore
import VAUDesignSystem

struct ScheduleAgenda: View {
    let entries: [ScheduleEntry]
    var lmsDeadlines: [LMSDeadlineItem] = []
    let bellSchedule: PeriodClockSchedule
    let language: AppLanguage
    let open: (ScheduleEntry) -> Void
    let room: (String) -> Void
    let lms: (String) -> Void
    var openLMSDeadline: ((LMSDeadlineItem) -> Void)? = nil

    var body: some View {
        // One minute clock for the visible agenda, independent of the calendar.
        TimelineView(.everyMinute) { context in
            LazyVStack(spacing: 12) {
                ForEach(entries) { entry in
                    ScheduleEntryCard(entry: entry, bellSchedule: bellSchedule, language: language,
                                      onSelect: { open(entry) }, onOpenRoom: room, onOpenLMS: lms)
                        .ticket(at: context.date)
                }

                ForEach(lmsDeadlines) { deadline in
                    LMSDeadlineAgendaCard(
                        deadline: deadline,
                        now: context.date,
                        language: language,
                        onOpen: {
                            if let openLMSDeadline {
                                openLMSDeadline(deadline)
                            } else if let ref = deadline.courseCode ?? deadline.courseID.map(String.init) {
                                lms(ref)
                            }
                        }
                    )
                }
            }
        }
    }
}

public struct ScheduleEntryCard: View {
    @Environment(\.vauPalette) private var palette

    private let entry: ScheduleEntry
    private let bellSchedule: PeriodClockSchedule
    private let language: AppLanguage
    private let onSelect: () -> Void
    private let onOpenRoom: (String) -> Void
    private let onOpenLMS: (String) -> Void

    public init(
        entry: ScheduleEntry,
        bellSchedule: PeriodClockSchedule,
        language: AppLanguage,
        onSelect: @escaping () -> Void,
        onOpenRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String) -> Void
    ) {
        self.entry = entry
        self.bellSchedule = bellSchedule
        self.language = language
        self.onSelect = onSelect
        self.onOpenRoom = onOpenRoom
        self.onOpenLMS = onOpenLMS
    }

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var agendaTime: Date?

    func ticket(at now: Date) -> Self {
        var copy = self
        copy.agendaTime = now
        return copy
    }

    public var body: some View {
        if let agendaTime {
            content(at: agendaTime)
        } else {
            TimelineView(.everyMinute) { clock in content(at: clock.date) }
        }
    }

    static func liveProgress(in interval: DateInterval?, at now: Date) -> Double? {
        guard let interval, now >= interval.start, now < interval.end else { return nil }
        return now.timeIntervalSince(interval.start) / interval.duration
    }

    private func content(at now: Date) -> some View {
        let interval = bellSchedule.resolveTimeInterval(for: entry)
        let range = bellSchedule.formattedTimeRange(for: entry)
        let progress = Self.liveProgress(in: interval, at: now)
        let live = progress != nil
        let ink: Color = live ? .white : palette.primaryInk
        let secondary: Color = live ? .white.opacity(0.85) : palette.secondaryInk
        let accent: Color = live ? .white : (entry.kind.isExam ? palette.accentCopper : palette.accentBlue)
        let stacked = textSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Button(action: onSelect) {
                times(range: range, progress: progress, ink: ink, secondary: secondary, accent: accent)
                    .frame(maxWidth: stacked ? .infinity : nil, maxHeight: stacked ? nil : .infinity)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            seam(stacked: stacked, ink: secondary)
            VStack(alignment: .leading, spacing: 0) {
                Button(action: onSelect) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if live, let interval {
                                VAUIcon("waveform").accessibilityHidden(true)
                                let remaining = max(1, Int(ceil(interval.end.timeIntervalSince(now) / 60)))
                                let status = L10n.string("home.remaining_minutes", language: language,
                                                          arguments: ["minutes": "\(remaining)"])
                                let exam = L10n.string("schedule.exam_badge", language: language)
                                Text(entry.kind.isExam ? "\(exam) · \(status)" : status)
                                    .monospacedDigit()
                                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                                    .animation(reduceMotion ? nil : VAUAnimation.snappy, value: remaining)
                                    .accessibilityLabel(L10n.string("home.live_now", language: language) + ", " + status)
                            } else if entry.kind.isExam {
                                VAUIcon("doc.text").accessibilityHidden(true)
                                Text(L10n.string("schedule.exam_badge", language: language))
                            } else {
                                Text(entry.courseCode.isEmpty ? L10n.string("schedule.lesson_badge", language: language)
                                     : entry.courseCode).monospaced()
                            }
                            Spacer(minLength: 2)
                            VAUIcon("chevron.right").font(.caption2)
                                .foregroundStyle(secondary).accessibilityHidden(true)
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(accent)
                        Text(entry.subjectName)
                            .font(.headline)
                            .foregroundStyle(ink)
                        if let info = metadata, !info.isEmpty {
                            Text(info).font(.subheadline).foregroundStyle(secondary)
                        }
                    }
                    .padding(.top, 14)
                    .padding(.bottom, hasActions ? 3 : 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.obsidianPressable(scale: 0.985))
                .accessibilityValue([range, period].compactMap { $0 }
                    .joined(separator: ", "))
                if hasActions {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 18) { actions }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 0) { actions }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .buttonStyle(.obsidianPressable)
                    .padding(.bottom, 3)
                }
            }
            .padding(.horizontal, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.leading)
        .background(live ? PassPrint.blue : palette.surface, in: .rect(cornerRadius: 19))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: live)
    }

    private var hasActions: Bool { entry.displayRoomCode?.isEmpty == false || entry.effectiveLMSCourseID != nil }

    private var period: String {
        if entry.startPeriod == entry.endPeriod {
            return L10n.string("schedule.period_single", language: language, arguments: ["period": "\(entry.startPeriod)"])
        }
        return L10n.string("schedule.period_range", language: language,
                           arguments: ["from": "\(entry.startPeriod)", "to": "\(entry.endPeriod)"])
            .replacingOccurrences(of: " - ", with: "–")
    }

    private func times(range time: String?, progress: Double?, ink: Color, secondary: Color, accent: Color) -> some View {
        let range = time?.components(separatedBy: " - ") ?? []
        let stacked = textSize >= .xxLarge
        return VStack(spacing: 6) {
            if stacked {
                Text(range.isEmpty ? "–" : range.joined(separator: " – ")).font(.headline).foregroundStyle(ink)
            } else {
                Text(range.first ?? "–").font(.headline.bold()).foregroundStyle(ink)
                GeometryReader { proxy in
                    let x = proxy.size.width / 2
                    let h = proxy.size.height
                    Path { path in
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: h))
                    }
                    .stroke(secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    if let progress {
                        VAUIcon("airplane")
                            .font(.system(size: 14))
                            .foregroundStyle(accent)
                            .rotationEffect(.degrees(90))
                            .position(x: x, y: 6 + (h - 12) * progress)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: progress)
                    } else if entry.kind.isExam {
                        Rectangle().fill(accent).frame(width: 7, height: 7)
                            .rotationEffect(.degrees(45)).position(x: x, y: h / 2)
                    }
                }
                .frame(width: 20, height: 28)
                Text(range.count == 2 ? range[1] : "–").font(.subheadline).foregroundStyle(secondary)
            }
            Text(period).font(.caption.weight(.medium)).foregroundStyle(secondary)
        }
        .monospacedDigit()
        .fixedSize(horizontal: !stacked, vertical: true)
        .frame(minWidth: stacked ? nil : 56)
        .multilineTextAlignment(.center)
    }

    private func seam(stacked: Bool, ink: Color) -> some View {
        let canvas = palette.canvas
        return Canvas { context, size in
            let a = stacked ? CGPoint(x: 0, y: size.height / 2) : CGPoint(x: size.width / 2, y: 0)
            let b = stacked ? CGPoint(x: size.width, y: size.height / 2) : CGPoint(x: size.width / 2, y: size.height)
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            context.stroke(line, with: .color(ink.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            for point in [a, b] {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)),
                             with: .color(canvas))
            }
        }
        .frame(width: stacked ? nil : 12, height: stacked ? 12 : nil)
        .accessibilityHidden(true)
    }

    private var metadata: String? {
        guard let exam = entry.kind.examMetadata else { return entry.lecturerName }
        var parts = [entry.courseCode].filter { !$0.isEmpty }
        if let seat = exam.seatNumber, !seat.isEmpty {
            parts.append(L10n.string("schedule.seat_no", language: language, arguments: ["seat": seat]))
        }
        if let minutes = exam.durationMinutes, minutes > 0 {
            parts.append(L10n.string("schedule.duration_minutes", language: language, arguments: ["minutes": "\(minutes)"]))
        }
        if let format = exam.formatTitle { parts.append(format) }
        if let sitting = exam.sitting {
            parts.append(L10n.string("schedule.exam_sitting", language: language, arguments: ["sitting": "\(sitting)"]))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var actions: some View {
        if let room = entry.displayRoomCode, !room.isEmpty {
            Button { onOpenRoom(room) } label: {
                Label(room, systemImage: "mappin.and.ellipse").frame(minHeight: 44)
            }
            .accessibilityHint(L10n.string("schedule.directions", language: language))
        }
        if let id = entry.effectiveLMSCourseID {
            Button { onOpenLMS(id) } label: {
                Label("LMS", systemImage: "arrow.up.right").frame(minHeight: 44)
            }
            .accessibilityLabel(L10n.string("schedule.open_lms", language: language))
        }
    }
}

/// Boarding-pass styled LMS assignment/quiz deadline card for the Schedule day timeline.
struct LMSDeadlineAgendaCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var textSize

    let deadline: LMSDeadlineItem
    let now: Date
    let language: AppLanguage
    let onOpen: () -> Void

    private var isVI: Bool { language == .vi }

    private var statusColor: Color {
        if deadline.isCompleted {
            return deadline.isSubmittedLate ? palette.warning : palette.success
        }
        if deadline.isOverdue(at: now) {
            return palette.danger
        }
        if deadline.dueDate.timeIntervalSince(now) <= 48 * 3600 {
            return palette.accentCopper
        }
        return palette.accentBlue
    }

    private var statusLabel: String {
        if deadline.isCompleted {
            if deadline.isSubmittedLate {
                return isVI ? "Nộp trễ" : "Submitted late"
            }
            return isVI ? "Đã nộp" : "Submitted"
        }
        return deadline.countdownLabel(at: now, language: language)
    }

    private static let clockFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm"
        return df
    }()

    private var clockText: String {
        Self.clockFormatter.string(from: deadline.dueDate)
    }

    var body: some View {
        let stacked = textSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))

        return Button(action: onOpen) {
            layout {
                timeStub(stacked: stacked)
                    .frame(maxWidth: stacked ? .infinity : nil, maxHeight: stacked ? nil : .infinity)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 12)

                ticketSeam(stacked: stacked)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        VAUIcon(deadline.kind == .quiz ? "checklist" : "graduationcap.fill")
                            .accessibilityHidden(true)
                        Text("LMS · \(deadline.kind.label(language: language))")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(statusLabel)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(statusColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(statusColor.opacity(palette.isDark ? 0.16 : 0.12), in: Capsule())
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(statusColor)

                    Text(deadline.title)
                        .font(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)

                    if !deadline.courseName.isEmpty {
                        Text(deadline.courseName)
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(2)
                    }

                    HStack(spacing: 10) {
                        Label(
                            isVI ? "Mở trên VAU LMS" : "Open in VAU LMS",
                            systemImage: "arrow.up.right"
                        )
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.accentBlue)

                        if !deadline.submittedFiles.isEmpty {
                            Text(
                                isVI
                                    ? "· \(deadline.submittedFiles.count) tệp đã nộp"
                                    : "· \(deadline.submittedFiles.count) file(s)"
                            )
                            .font(.caption)
                            .foregroundStyle(palette.tertiaryInk)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .background(palette.surface, in: .rect(cornerRadius: 19))
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable(scale: 0.985))
    }

    private func timeStub(stacked: Bool) -> some View {
        VStack(spacing: 6) {
            Text(clockText)
                .font(.headline.bold())
                .foregroundStyle(palette.primaryInk)

            if !stacked {
                GeometryReader { proxy in
                    let x = proxy.size.width / 2
                    let h = proxy.size.height
                    Path { path in
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: h))
                    }
                    .stroke(palette.secondaryInk.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    Image(systemName: deadline.isCompleted ? "checkmark.circle.fill" : "clock.badge.exclamationmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .background(palette.surface, in: Circle())
                        .position(x: x, y: h / 2)
                }
                .frame(width: 22, height: 26)
            }

            Text(isVI ? "Hạn nộp" : "Due")
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.secondaryInk)
        }
        .monospacedDigit()
        .fixedSize(horizontal: !stacked, vertical: true)
        .frame(minWidth: stacked ? nil : 56)
        .multilineTextAlignment(.center)
    }

    private func ticketSeam(stacked: Bool) -> some View {
        let canvas = palette.canvas
        let ink = palette.secondaryInk
        return Canvas { context, size in
            let a = stacked ? CGPoint(x: 0, y: size.height / 2) : CGPoint(x: size.width / 2, y: 0)
            let b = stacked ? CGPoint(x: size.width, y: size.height / 2) : CGPoint(x: size.width / 2, y: size.height)
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            context.stroke(line, with: .color(ink.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            for point in [a, b] {
                context.fill(
                    Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)),
                    with: .color(canvas)
                )
            }
        }
        .frame(width: stacked ? nil : 12, height: stacked ? 12 : nil)
        .accessibilityHidden(true)
    }
}
