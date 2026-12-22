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
                                   subjectName: "Khí động học", roomCode: "A303",
                                   date: now, startPeriod: 1, endPeriod: 3,
                                   startTimeText: "08:00", endTimeText: "10:30")
        return ScheduleEntrySnapshot(date: Calendar.current.startOfDay(for: now),
                                     agenda: WidgetAgenda(entries: [sample], bells: .defaultVAU,
                                                          language: .vi, date: now))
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
    private var large: Bool { family == .systemLarge }
    private var full: Bool { rendering == .fullColor && showsBackground }
    private var stock: Color {
        scheme == .dark ? Color(red: 0.055, green: 0.08, blue: 0.13) : Color(red: 0.992, green: 0.989, blue: 0.968)
    }
    private var blue: Color { Color(red: 0.045, green: 0.235, blue: 0.58) }
    private var accent: Color { scheme == .dark ? Color(red: 0.52, green: 0.77, blue: 1) : blue }

    var body: some View {
        let classes = entry.agenda?.remaining(at: entry.date) ?? []
        GeometryReader { geometry in
            if let first = classes.first {
                let height = geometry.size.height
                let head = large ? min(158, height * 0.47) : height
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        if small {
                            VStack(spacing: 0) {
                                ticket(first)
                                pocketStub(first)
                            }
                        } else {
                            ticket(first)
                        }
                        if !small {
                            gate(first).frame(width: gateWidth(geometry.size.width))
                        }
                    }
                    .frame(width: geometry.size.width, height: head)
                    .overlay { tearLine }
                    if large {
                        connections(Array(classes.dropFirst().prefix(3)))
                            .frame(height: height - head)
                    }
                }
                .privacySensitive()
            } else {
                empty
            }
        }
        .environment(\.locale, Locale(identifier: vi ? "vi_VN" : "en_GB"))
        .widgetURL(URL(string: "vauedu://schedule"))
        .containerBackground(for: .widget) { stock }
    }

    private func time(_ date: Date) -> Text {
        Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private func ticket(_ item: WidgetAgenda.Class) -> some View {
        let active = entry.date >= item.start
        let ink: Color = item.isExam ? (scheme == .dark ? .orange : .brown) : accent
        let label = active ? (vi ? "ĐANG HỌC" : "IN CLASS") : (vi ? "SẮP TỚI" : "NEXT")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: item.isExam ? "pencil" : "airplane.departure")
                Text(item.isExam ? (vi ? "LỊCH THI" : "EXAM") : label)
                Spacer(minLength: 1)
                if !small {
                    Text(item.start, format: .dateTime.weekday(.abbreviated))
                }
                Text(item.start, format: .dateTime.day(.twoDigits).month(.twoDigits))
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(ink).widgetAccentable()
            .lineLimit(1).minimumScaleFactor(0.74)
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 6) {
                time(item.start)
                    .font(.system(size: small ? 34 : 33, weight: .bold))
                    .tracking(-1.3).layoutPriority(1)
                if !small {
                    routeLine
                    time(item.end)
                        .font(.system(size: 17, weight: .semibold)).layoutPriority(1)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            Text(item.subject)
                .font(.system(size: small ? 12.5 : 16, weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.74)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if active {
                ProgressView(timerInterval: item.start...item.end, countsDown: false)
                    .labelsHidden().tint(ink).frame(height: 4)
            }
        }
        .padding(.horizontal, small ? 14 : 17).padding(.vertical, small ? 9 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func roomLabel(_ item: WidgetAgenda.Class) -> String {
        guard let room = item.room?.trimmingCharacters(in: .whitespacesAndNewlines), !room.isEmpty else { return "—" }
        for prefix in ["phòng ", "room "] where room.lowercased().hasPrefix(prefix) {
            let code = room.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if !code.isEmpty { return code }
        }
        return room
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
                Image(systemName: "door.left.hand.open").font(.caption2)
            }
            Text(roomLabel(item)).bold().truncationMode(.middle)
            Spacer(minLength: 2)
            Image(systemName: "arrow.right").font(.caption2)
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
        Canvas { context, size in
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
        // One coordinate space for the origin, evenly spaced dots and fuselage.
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
            // Mirror the wings around the same centerline as the dotted path.
            var plane = Path()
            plane.move(to: CGPoint(x: nose, y: y))
            let half: [CGPoint] = [
                .init(x: -1.6, y: 1.15), .init(x: -5, y: 1.15),
                .init(x: -8.7, y: 6), .init(x: -10.2, y: 6),
                .init(x: -8, y: 1.1), .init(x: -11.6, y: 0.75),
                .init(x: -13.1, y: 2.4), .init(x: -14, y: 2.4), .init(x: -13.4, y: 0)
            ]
            for point in half { plane.addLine(to: CGPoint(x: nose + point.x, y: y + point.y)) }
            for point in half.reversed() { plane.addLine(to: CGPoint(x: nose + point.x, y: y - point.y)) }
            plane.closeSubpath()
            context.fill(plane, with: ink)
        }
        .frame(minWidth: 26, maxWidth: .infinity).frame(height: 16)
        .foregroundStyle(accent).accessibilityHidden(true)
    }

    private func gate(_ item: WidgetAgenda.Class) -> some View {
        VStack(spacing: 2) {
            FlightStamp()
                .frame(maxWidth: 82, maxHeight: 72)
                .accessibilityHidden(true)
            Text(vi ? "PHÒNG" : "ROOM")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(2).opacity(0.86)
            Text(roomLabel(item))
                .font(.system(size: 26, weight: .bold)).tracking(-0.5)
                .lineLimit(2).minimumScaleFactor(0.46)
                .layoutPriority(1)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 7).padding(.top, 8).padding(.bottom, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(stubInk(item))
        .background(ticketInk(item))
        .widgetAccentable()
    }

    private func connections(_ classes: [WidgetAgenda.Class]) -> some View {
        VStack(spacing: 0) {
            Divider()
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
        }.padding(.horizontal, 17).padding(.bottom, 8)
    }

    private var empty: some View {
        let current = entry.agenda.map { entry.date < $0.expiresAt } ?? false
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("VAU")
                    .font(.caption.bold().monospaced()).tracking(1)
                Spacer()
                Image(systemName: current ? "calendar.badge.checkmark" : "arrow.clockwise")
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
        .configurationDisplayName("Lịch học VAU")
        .description("Xem giờ học, lịch thi và phòng học trong tuần.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
