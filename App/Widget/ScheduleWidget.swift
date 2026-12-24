import SwiftUI
import WidgetKit
import VAUCore

struct ScheduleEntrySnapshot: TimelineEntry {
    let date: Date
    let agenda: WidgetAgenda?
}

struct ScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScheduleEntrySnapshot {
        let now = Date()
        let sample = ScheduleEntry(id: "preview", kind: .lesson, courseCode: "",
                                   subjectName: "Lập trình cơ bản", roomCode: "K405",
                                   date: now, startPeriod: 6, endPeriod: 9,
                                   startTimeText: "12:00", endTimeText: "15:35")
        let sampleLMS = WidgetAgenda.LMSSnapshot(
            activeSemesterLabel: "HK2 26-27",
            percentageInt: 73,
            completedTasks: 24,
            totalTasks: 33,
            pendingTasks: 9,
            submittedLateCount: 1,
            tasks: [
                WidgetAgenda.LMSTask(
                    id: "preview-a1",
                    title: "Bài tập Thực hành Chương 3",
                    courseName: "Kiến trúc máy tính",
                    dueDate: now.addingTimeInterval(18 * 3600),
                    kind: .assignment
                ),
                WidgetAgenda.LMSTask(
                    id: "preview-q1",
                    title: "Trắc nghiệm Chương 2",
                    courseName: "Lập trình cơ bản",
                    dueDate: now.addingTimeInterval(3 * 86_400),
                    kind: .quiz
                ),
            ],
            updatedAt: now
        )
        return ScheduleEntrySnapshot(
            date: Calendar.current.startOfDay(for: now),
            agenda: WidgetAgenda(
                entries: [sample],
                bells: .defaultVAU,
                language: .vi,
                date: now,
                lms: sampleLMS
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ScheduleEntrySnapshot) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        completion(ScheduleEntrySnapshot(date: .now, agenda: WidgetAgendaStore.shared.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleEntrySnapshot>) -> Void) {
        let now = Date()
        let agenda = WidgetAgendaStore.shared.load()
        let dates = agenda?.refreshDates(from: now) ?? [now]
        let entries = dates.map { ScheduleEntrySnapshot(date: $0, agenda: agenda) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3600))))
    }
}

struct AgendaFace: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorScheme) private var scheme
    let entry: ScheduleEntrySnapshot

    private var vi: Bool { (entry.agenda?.language ?? .vi) == .vi }
    private let pocketHeight: CGFloat = 39
    private func gateWidth(_ width: CGFloat) -> CGFloat { (width * 0.285).rounded() }
    private var small: Bool { family == .systemSmall }
    private var medium: Bool { family == .systemMedium }
    private var large: Bool { family == .systemLarge }
    private var full: Bool { rendering == .fullColor && showsBackground }
    private var stock: Color {
        scheme == .dark ? Color(red: 0.055, green: 0.08, blue: 0.13) : Color(red: 0.992, green: 0.989, blue: 0.968)
    }
    private var blue: Color { Color(red: 0.045, green: 0.235, blue: 0.58) }
    private var accent: Color { scheme == .dark ? Color(red: 0.52, green: 0.77, blue: 1) : blue }
    private var copper: Color { scheme == .dark ? Color(red: 0.96, green: 0.67, blue: 0.36) : Color(red: 0.76, green: 0.39, blue: 0.08) }
    private var danger: Color { scheme == .dark ? Color(red: 1.0, green: 0.44, blue: 0.42) : Color(red: 0.80, green: 0.18, blue: 0.16) }
    private var emerald: Color { scheme == .dark ? Color(red: 0.36, green: 0.84, blue: 0.56) : Color(red: 0.11, green: 0.56, blue: 0.32) }
    private var lms: WidgetAgenda.LMSSnapshot? {
        guard !small else { return nil }
        return entry.agenda?.lms
    }

    var body: some View {
        let classes = entry.agenda?.remaining(at: entry.date) ?? []
        GeometryReader { geometry in
            if let first = classes.first {
                let height = geometry.size.height
                let hasLMS = lms != nil
                let head: CGFloat = large ? (hasLMS ? min(132, height * 0.37) : min(158, height * 0.47)) : height
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        if small {
                            VStack(spacing: 0) {
                                ticket(first, compactMediumLMS: false)
                                pocketStub(first)
                            }
                        } else {
                            ticket(first, compactMediumLMS: medium && hasLMS)
                        }
                        if !small {
                            gate(first, compact: large && hasLMS)
                                .frame(width: gateWidth(geometry.size.width))
                        }
                    }
                    .frame(width: geometry.size.width, height: head)
                    .overlay { tearLine }

                    if large {
                        largeLowerDeck(
                            remainingClasses: Array(classes.dropFirst()),
                            lms: lms,
                            availableHeight: height - head
                        )
                        .frame(height: height - head)
                    }
                }
                .privacySensitive()
            } else if let lms, !small {
                lmsOnlyFace(lms, size: geometry.size)
                    .privacySensitive()
            } else {
                empty
            }
        }
        .environment(\.locale, Locale(identifier: vi ? "vi_VN" : "en_GB"))
        .symbolRenderingMode(.monochrome)
        .widgetURL(URL(string: "vauedu://schedule"))
        .containerBackground(for: .widget) { stock }
    }

    private func time(_ date: Date) -> Text {
        Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private func ticket(_ item: WidgetAgenda.Class, compactMediumLMS: Bool) -> some View {
        let active = entry.date >= item.start
        let ink: Color = item.isExam ? (scheme == .dark ? .orange : .brown) : accent
        let label = active ? (vi ? "ĐANG HỌC" : "IN CLASS") : (vi ? "SẮP TỚI" : "NEXT")
        return VStack(alignment: .leading, spacing: compactMediumLMS ? 2 : 3) {
            HStack(spacing: 5) {
                Image(systemName: item.isExam ? "pencil" : "airplane.departure")
                    .fontWeight(.medium)
                Text(item.isExam ? (vi ? "LỊCH THI" : "EXAM") : label)
                Spacer(minLength: 1)
                if !small {
                    Text(item.start, format: .dateTime.weekday(.abbreviated))
                }
                Text(item.start, format: .dateTime.day(.twoDigits).month(.twoDigits))
            }
            .font(.system(size: compactMediumLMS ? 10 : 11, weight: .bold, design: .monospaced))
            .foregroundStyle(ink).widgetAccentable()
            .lineLimit(1).minimumScaleFactor(0.74)

            if !compactMediumLMS {
                Spacer(minLength: 0)
            }

            HStack(alignment: .center, spacing: 6) {
                time(item.start)
                    .font(.system(size: small ? 34 : (compactMediumLMS ? 27 : 32), weight: .bold))
                    .tracking(-1.2).layoutPriority(1)
                if !small {
                    routeLine
                    time(item.end)
                        .font(.system(size: compactMediumLMS ? 14 : 17, weight: .semibold)).layoutPriority(1)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)

            Text(item.subject)
                .font(.system(size: small ? 12.5 : (compactMediumLMS ? 13.5 : 15.5), weight: .semibold))
                .lineLimit(compactMediumLMS ? 1 : 2).minimumScaleFactor(0.74)
                .layoutPriority(1)

            if active {
                ProgressView(timerInterval: item.start...item.end, countsDown: false)
                    .labelsHidden().tint(ink).frame(height: 3.5)
            }

            if compactMediumLMS, let lms {
                Spacer(minLength: 2)
                mediumLMSFooter(lms)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, small ? 14 : 15)
        .padding(.vertical, small ? 9 : (compactMediumLMS ? 10 : 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Medium Widget LMS Footer Strip

    private func mediumLMSFooter(_ lms: WidgetAgenda.LMSSnapshot) -> some View {
        let tasks = lms.prioritizedTasks(at: entry.date)
        let topTask = tasks.first
        let barColor = lmsBarColor(lms)

        return Link(destination: URL(string: "vauedu://lms")!) {
            VStack(alignment: .leading, spacing: 4) {
                Rectangle()
                    .fill(Color.primary.opacity(scheme == .dark ? 0.14 : 0.10))
                    .frame(height: 0.6)

                HStack(spacing: 6) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .widgetAccentable()

                    Text("LMS \(lms.percentageInt)%")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.primary)

                    miniRunwayBar(fraction: lms.progressFraction, tint: barColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 4)

                    Text("\(lms.completedTasks)/\(lms.totalTasks)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let task = topTask {
                    let urgency = taskAccent(task)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(urgency)
                            .frame(width: 5, height: 5)

                        Text(task.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Text(dueBadge(for: task))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(urgency)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(emerald)
                            .frame(width: 5, height: 5)
                        Text(vi ? "Đã hoàn thành bài tập sắp tới" : "All caught up on LMS")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - Large Widget Lower Deck (LMS + Connections)

    @ViewBuilder
    private func largeLowerDeck(
        remainingClasses: [WidgetAgenda.Class],
        lms: WidgetAgenda.LMSSnapshot?,
        availableHeight: CGFloat
    ) -> some View {
        if let lms {
            let hasMoreClasses = !remainingClasses.isEmpty
            let maxTasks = hasMoreClasses ? 2 : 4
            let prioritized = Array(lms.prioritizedTasks(at: entry.date).prefix(maxTasks))
            VStack(spacing: 0) {
                Divider()

                Link(destination: URL(string: "vauedu://lms")!) {
                    largeLMSSection(lms: lms, tasks: prioritized, expanded: !hasMoreClasses)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)

                if hasMoreClasses {
                    Divider()
                        .padding(.horizontal, 16)
                    connections(Array(remainingClasses.prefix(2)), showTopDivider: false)
                        .frame(maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.checkmark")
                            .font(.caption2)
                        Text(vi ? "Buổi học cuối trong tuần" : "Last class this week")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 10)
                }
            }
        } else {
            connections(Array(remainingClasses.prefix(3)), showTopDivider: true)
        }
    }

    private func largeLMSSection(
        lms: WidgetAgenda.LMSSnapshot,
        tasks: [WidgetAgenda.LMSTask],
        expanded: Bool
    ) -> some View {
        let barColor = lmsBarColor(lms)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                    .widgetAccentable()

                Text("VAU LMS")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(accent)
                    .widgetAccentable()

                if let term = lms.activeSemesterLabel, !term.isEmpty {
                    Text(term)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Text("\(lms.percentageInt)%")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Text("· \(lms.completedTasks)/\(lms.totalTasks)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            miniRunwayBar(fraction: lms.progressFraction, tint: barColor)
                .frame(height: 4.5)

            if tasks.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(emerald)
                    Text(vi ? "Không có bài tập nào sắp đến hạn" : "No upcoming LMS assignments")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.top, 2)
            } else {
                VStack(alignment: .leading, spacing: expanded ? 7 : 5) {
                    ForEach(tasks) { task in
                        lmsTaskRow(task)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func lmsTaskRow(_ task: WidgetAgenda.LMSTask) -> some View {
        let urgency = taskAccent(task)
        return HStack(alignment: .center, spacing: 8) {
            Capsule()
                .fill(urgency)
                .frame(width: 2.5, height: 26)
                .widgetAccentable()

            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !task.courseName.isEmpty {
                    Text(task.courseName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 1) {
                Text(dueBadge(for: task))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(urgency)
                    .lineLimit(1)
                if let due = task.dueDate {
                    Text(due, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).day(.twoDigits).month(.twoDigits))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    // MARK: - LMS-Focused Board When No More Classes Remain (Medium & Large)

    private func lmsOnlyFace(_ lms: WidgetAgenda.LMSSnapshot, size: CGSize) -> some View {
        let maxTasks = large ? 4 : 2
        let tasks = Array(lms.prioritizedTasks(at: entry.date).prefix(maxTasks))
        let barColor = lmsBarColor(lms)

        return Link(destination: URL(string: "vauedu://lms")!) {
            VStack(alignment: .leading, spacing: large ? 10 : 7) {
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                        .widgetAccentable()
                    Text("VAU LMS")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(accent)
                        .widgetAccentable()
                    if let term = lms.activeSemesterLabel, !term.isEmpty {
                        Text(term)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(vi ? "Hết lịch tuần này" : "No more classes")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(lms.percentageInt)%")
                        .font(.system(size: large ? 34 : 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .tracking(-0.8)
                    Text(vi ? "\(lms.completedTasks)/\(lms.totalTasks) nhiệm vụ" : "\(lms.completedTasks)/\(lms.totalTasks) tasks")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if lms.pendingTasks > 0 {
                        Text(vi ? "\(lms.pendingTasks) chưa nộp" : "\(lms.pendingTasks) due")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(copper)
                    }
                }

                miniRunwayBar(fraction: lms.progressFraction, tint: barColor)
                    .frame(height: 5)

                if tasks.isEmpty {
                    Spacer(minLength: 0)
                    Label(
                        vi ? "Đã hoàn thành mọi bài tập sắp tới" : "All caught up on LMS tasks",
                        systemImage: "checkmark.seal.fill"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(emerald)
                    Spacer(minLength: 0)
                } else {
                    VStack(alignment: .leading, spacing: large ? 9 : 6) {
                        ForEach(tasks) { task in
                            lmsTaskRow(task)
                        }
                    }
                    .padding(.top, 2)
                    Spacer(minLength: 0)
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func miniRunwayBar(fraction: Double, tint: Color) -> some View {
        let clamped = min(max(fraction, 0), 1)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(scheme == .dark ? 0.14 : 0.10))
                if clamped > 0 {
                    Capsule()
                        .fill(tint)
                        .frame(width: max(6, geo.size.width * clamped))
                        .widgetAccentable()
                }
            }
        }
    }

    private func lmsBarColor(_ lms: WidgetAgenda.LMSSnapshot) -> Color {
        if !full { return .primary.opacity(0.65) }
        if lms.percentageInt >= 85 { return emerald }
        return accent
    }

    private func taskAccent(_ task: WidgetAgenda.LMSTask) -> Color {
        guard let due = task.dueDate else { return accent }
        let remaining = due.timeIntervalSince(entry.date)
        if remaining <= 0 { return danger }
        if remaining <= 48 * 3600 { return copper }
        return accent
    }

    private func dueBadge(for task: WidgetAgenda.LMSTask) -> String {
        guard let due = task.dueDate else {
            return vi ? "Đang mở" : "Open"
        }
        let delta = due.timeIntervalSince(entry.date)
        if delta <= 0 {
            return vi ? "Quá hạn" : "Late"
        }
        let mins = max(1, Int((delta / 60).rounded()))
        if mins < 60 {
            return vi ? "Còn \(mins)p" : "\(mins)m"
        }
        let hours = mins / 60
        if hours < 24 {
            return vi ? "Còn \(hours)g" : "\(hours)h"
        }
        let days = hours / 24
        return vi ? "Còn \(days) ngày" : "\(days)d"
    }

    private func roomLabel(_ item: WidgetAgenda.Class) -> String {
        RoomCodeNormalizer.displayCode(for: item.room) ?? "—"
    }

    private func ticketInk(_ item: WidgetAgenda.Class) -> Color {
        if !full { return .primary.opacity(0.10) }
        return item.isExam ? Color(red: 0.97, green: 0.65, blue: 0.22) : blue
    }

    private func stubInk(_ item: WidgetAgenda.Class) -> Color {
        if !full { return .primary }
        return item.isExam ? Color(red: 0.18, green: 0.10, blue: 0.02) : .white
    }

    private func pocketStub(_ item: WidgetAgenda.Class) -> some View {
        HStack(spacing: 4) {
            if roomLabel(item).count <= 6 {
                Image(systemName: "door.left.hand.open").fontWeight(.medium).font(.caption2)
            }
            Text(roomLabel(item)).bold().truncationMode(.middle)
            Spacer(minLength: 2)
            Image(systemName: "arrow.right").fontWeight(.medium).font(.caption2)
            time(item.end)
        }
        .font(.system(size: 14, weight: .medium, design: .monospaced))
        .foregroundStyle(stubInk(item))
        .lineLimit(1).minimumScaleFactor(0.65)
        .padding(.horizontal, 15).padding(.bottom, 2).frame(height: pocketHeight)
        .background(ticketInk(item))
        .widgetAccentable()
    }

    // Draw across both pieces of paper, outside the tinted stub. WidgetKit
    // supplies an opaque background, so use a contrasting recess at each edge.
    private var tearLine: some View {
        Canvas { [small] context, size in
            let length = small ? size.width : size.height
            let seam = small ? size.height - pocketHeight : size.width - gateWidth(size.width)
            let radius: CGFloat = 6
            func point(_ along: CGFloat) -> CGPoint {
                small ? CGPoint(x: along, y: seam) : CGPoint(x: seam, y: along)
            }
            let recess = full ? (scheme == .dark ? Color(white: 0.33) : Color(white: 0.78)) : .primary.opacity(0.4)
            for end in [CGFloat.zero, length] {
                let center = point(end)
                let bounds = CGRect(x: center.x - radius, y: center.y - radius,
                                    width: 2 * radius, height: 2 * radius)
                context.fill(Path(ellipseIn: bounds), with: .color(recess))
            }
            // The dash centers, punch centers and edge of the stub share one axis.
            let span = length - 2 * (radius + 4)
            let count = max(1, Int(span / 6))
            let pitch = span / CGFloat(count)
            var cuts = Path()
            for index in 0..<count {
                let mid = radius + 4 + (CGFloat(index) + 0.5) * pitch
                cuts.move(to: point(mid - 1.25))
                cuts.addLine(to: point(mid + 1.25))
            }
            let ink = full ? Color(red: 0.53, green: 0.59, blue: 0.66) : Color.primary.opacity(0.48)
            context.stroke(cuts, with: .color(ink), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var routeLine: some View {
        // Reserve the trailing 14 points for the aircraft symbol.
        Canvas { context, size in
            let y = size.height / 2
            let nose = size.width
            let ink = GraphicsContext.Shading.foreground
            func dot(at x: CGFloat, radius: CGFloat) {
                let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: ink)
            }
            dot(at: 2, radius: 2)
            let tail = nose - 14
            let intervals = max(2, Int((tail - 2) / 5))
            for index in 1..<intervals {
                dot(at: 2 + CGFloat(index) * (tail - 2) / CGFloat(intervals), radius: 0.95)
            }
        }
        .overlay(alignment: .trailing) {
            Image(systemName: "airplane")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 14)
        }
        .frame(minWidth: 26, maxWidth: .infinity).frame(height: 16)
        .foregroundStyle(accent).accessibilityHidden(true)
    }

    private func gate(_ item: WidgetAgenda.Class, compact: Bool = false) -> some View {
        VStack(spacing: compact ? 1 : 2) {
            FlightStamp()
                .frame(maxWidth: compact ? 64 : 82, maxHeight: compact ? 56 : 72)
                .accessibilityHidden(true)
            Text(vi ? "PHÒNG" : "ROOM")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .tracking(2).opacity(0.86)
            Text(roomLabel(item))
                .font(.system(size: compact ? 23 : 26, weight: .bold)).tracking(-0.5)
                .lineLimit(2).minimumScaleFactor(0.46)
                .layoutPriority(1)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 7).padding(.top, compact ? 6 : 8).padding(.bottom, compact ? 8 : 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(stubInk(item))
        .background(ticketInk(item))
        .widgetAccentable()
    }

    private func connections(_ classes: [WidgetAgenda.Class], showTopDivider: Bool = true) -> some View {
        VStack(spacing: 0) {
            if showTopDivider {
                Divider()
            }
            if classes.isEmpty {
                Spacer()
                Label(vi ? "Buổi cuối tuần này" : "Last class this week", systemImage: "calendar.badge.checkmark")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(Array(classes.enumerated()), id: \.offset) { index, item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            time(item.start).font(.subheadline.monospacedDigit().bold())
                            Text(item.start, format: .dateTime.day(.twoDigits).month(.twoDigits))
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }.frame(width: 46, alignment: .leading)
                        VStack(spacing: 3) {
                            Rectangle().opacity(index == 0 ? 0 : 0.38)
                            Circle().stroke(lineWidth: 1.5).frame(width: 6, height: 6)
                                .foregroundStyle(item.isExam ? .orange : accent)
                            Rectangle().opacity(index == classes.count - 1 ? 0 : 0.38)
                        }
                        .frame(width: 1).foregroundStyle(accent)
                        if item.isExam {
                            Text(vi ? "Thi" : "Exam").font(.caption.bold()).foregroundStyle(.orange)
                        }
                        Text(item.subject).font(.subheadline.weight(.medium)).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(roomLabel(item)).font(.subheadline.bold().monospaced())
                            .foregroundStyle(accent).frame(maxWidth: 65, alignment: .trailing)
                    }
                    .lineLimit(1).minimumScaleFactor(0.74)
                    .frame(maxHeight: .infinity)
                }
            }
        }.padding(.horizontal, 16).padding(.bottom, 8)
    }

    private var empty: some View {
        let current = entry.agenda.map { entry.date < $0.expiresAt } ?? false
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("VAU")
                    .font(.caption.bold().monospaced()).tracking(1)
                Spacer()
                Image(systemName: current ? "calendar.badge.checkmark" : "arrow.clockwise")
                    .fontWeight(.medium)
            }.foregroundStyle(accent).widgetAccentable()
            if large {
                FlightStamp().foregroundStyle(accent).frame(maxWidth: .infinity).accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Text(current ? (vi ? "Đã hết lịch tuần này" : "No more classes this week")
                         : (vi ? "Mở VAU để cập nhật lịch" : "Open VAU to refresh your schedule"))
                .font(small ? .headline : .title3.bold()).lineLimit(3).minimumScaleFactor(0.8)
            routeLine.padding(.top, 4)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// A plan view of the academy's trijet, printed in one ink for tinted widgets.
private struct FlightStamp: View {
    var body: some View {
        Canvas { c, size in
            let scale = min(size.width, size.height) / 80
            c.translateBy(x: size.width / 2, y: size.height / 2)
            c.scaleBy(x: scale, y: scale)
            let ink = GraphicsContext.Shading.foreground
            c.drawLayer { plate in
                plate.opacity = 0.42
                plate.stroke(Path(ellipseIn: CGRect(x: -32, y: -32, width: 64, height: 64)), with: ink, lineWidth: 0.7)
                for i in 0..<36 {
                    var tick = Path()
                    tick.move(to: .init(x: 0, y: -35))
                    tick.addLine(to: .init(x: 0, y: i.isMultiple(of: 3) ? -39 : -36.5))
                    plate.stroke(tick, with: ink, lineWidth: 1)
                    plate.rotate(by: .degrees(10))
                }
            }
            c.rotate(by: .degrees(36))
            for side: CGFloat in [-1, 1] {
                c.drawLayer { half in
                    half.scaleBy(x: side, y: 1)
                    var wing = Path()
                    wing.addLines([.init(x: 0, y: -6), .init(x: 29, y: 0), .init(x: 29, y: 3),
                                   .init(x: 0, y: 4)])
                    half.fill(wing, with: ink)
                    half.fill(Path(roundedRect: CGRect(x: 4, y: 11, width: 3.5, height: 9), cornerRadius: 1.5), with: ink)
                    var tail = Path()
                    tail.addLines([.init(x: 0, y: 19), .init(x: 10, y: 23), .init(x: 10, y: 25), .init(x: 0, y: 24)])
                    half.fill(tail, with: ink)
                }
            }
            c.fill(Path(roundedRect: CGRect(x: -3, y: -27, width: 6, height: 48), cornerRadius: 3), with: ink)
            c.fill(Path(ellipseIn: CGRect(x: -1.6, y: 12, width: 3.2, height: 16)), with: ink)
        }
    }
}

@main
struct VAUScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetAgenda.kind, provider: ScheduleProvider()) { entry in
            AgendaFace(entry: entry)
        }
        .contentMarginsDisabled()
        .configurationDisplayName("Lịch học & LMS VAU")
        .description("Xem giờ học, phòng học, tiến độ VAU LMS và bài tập sắp tới hạn.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
