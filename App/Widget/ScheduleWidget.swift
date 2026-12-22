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
                                                          language: .vi, demo: true, date: now))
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
    private var small: Bool { family == .systemSmall }
    private var large: Bool { family == .systemLarge }
    private var full: Bool { rendering == .fullColor && showsBackground }
    private var stock: Color {
        scheme == .dark ? Color(red: 0.055, green: 0.08, blue: 0.13) : Color(red: 0.992, green: 0.989, blue: 0.968)
    }
    private var blue: Color { Color(red: 0.035, green: 0.205, blue: 0.51) }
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
                            gate(first).frame(width: geometry.size.width * 0.285)
                        }
                    }
                    .frame(height: head)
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
        let label = active ? (vi ? "Đang học" : "In class") : (vi ? "Sắp tới" : "Next")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: item.isExam ? "pencil" : active ? "waveform" : "airplane.departure")
                Text(item.isExam ? (vi ? "Thi" : "Exam") : label)
                if entry.agenda?.demo == true { Text("· Demo") }
                Spacer(minLength: 2)
                Text(item.start, format: .dateTime.day(.twoDigits).month(.twoDigits))
                    .monospacedDigit()
            }
            .font(.caption2.bold()).foregroundStyle(ink).widgetAccentable()
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                time(item.start)
                    .font(.system(size: small ? 32 : 38, weight: .semibold, design: .rounded))
                    .tracking(-1.1).monospacedDigit()
                if !small {
                    Text("–").foregroundStyle(.tertiary)
                    time(item.end).font(.subheadline.monospacedDigit().bold()).foregroundStyle(.secondary)
                }
            }.lineLimit(1).minimumScaleFactor(0.68)
            Text(item.subject)
                .font(small ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                .lineLimit(2).minimumScaleFactor(0.78)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if active {
                ProgressView(timerInterval: item.start...item.end, countsDown: false)
                    .labelsHidden().tint(ink).frame(height: 4)
            } else if !small {
                routeLine
            }
        }
        .padding(.horizontal, small ? 14 : 17).padding(.vertical, small ? 10 : 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func pocketStub(_ item: WidgetAgenda.Class) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "mappin").font(.caption2)
            Text(item.room ?? "—").bold()
            Spacer(minLength: 2)
            Image(systemName: "arrow.right").font(.caption2)
            time(item.end)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(full ? Color.white : .primary)
        .lineLimit(1).minimumScaleFactor(0.68)
        .padding(.horizontal, 15).padding(.bottom, 2).frame(height: 36)
        .background(full ? blue : Color.primary.opacity(0.12))
        .overlay(alignment: .top) {
            if full {
                HStack {
                    Circle().frame(width: 12).offset(x: -6)
                    Spacer()
                    Circle().frame(width: 12).offset(x: 6)
                }
                .frame(height: 12).offset(y: -6).foregroundStyle(stock)
            }
        }
        .widgetAccentable()
    }

    private var routeLine: some View {
        HStack(spacing: 5) {
            Circle().frame(width: 4)
            GeometryReader { geometry in
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 4))
                    p.addLine(to: CGPoint(x: geometry.size.width, y: 4))
                }.stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            Image(systemName: "airplane").font(.system(size: 11))
        }
        .frame(height: 8).foregroundStyle(accent.opacity(0.66)).accessibilityHidden(true)
    }

    private func gate(_ item: WidgetAgenda.Class) -> some View {
        VStack(spacing: 5) {
            Text(vi ? "PHÒNG" : "ROOM")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1.5).opacity(0.85)
            Text(item.room ?? "—")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .lineLimit(2).minimumScaleFactor(0.48)
            Text(item.start, format: .dateTime.weekday(.abbreviated))
                .font(.caption.weight(.medium))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(full ? Color.white : .primary)
        .background(full ? blue : Color.primary.opacity(0.09))
        .overlay(alignment: .leading) {
            GeometryReader { geometry in
                let h = geometry.size.height
                Path { p in
                    p.move(to: .init(x: 0, y: 0))
                    p.addLine(to: .init(x: 0, y: h))
                }.stroke(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                if full {
                    ForEach(0..<2, id: \.self) { edge in
                        Circle().fill(stock).frame(width: 14, height: 14)
                            .position(x: 0, y: edge == 0 ? 0 : h)
                    }
                }
            }
        }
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
                    if index > 0 { Divider() }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            time(item.start).font(.subheadline.monospacedDigit().bold())
                            Text(item.start, format: .dateTime.day(.twoDigits).month(.twoDigits))
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }.frame(width: 48, alignment: .leading)
                        if item.isExam {
                            Text(vi ? "Thi" : "Exam").font(.caption.bold()).foregroundStyle(.orange)
                        }
                        Text(item.subject).font(.subheadline.weight(.medium)).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.room ?? "—").font(.caption.bold().monospaced())
                            .foregroundStyle(accent).frame(maxWidth: 64, alignment: .trailing)
                    }
                    .lineLimit(1).minimumScaleFactor(0.76)
                    .frame(maxHeight: .infinity)
                }
            }
        }.padding(.horizontal, 17).padding(.bottom, 8)
    }

    private var empty: some View {
        let current = entry.agenda.map { entry.date < $0.expiresAt } ?? false
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(entry.agenda?.demo == true ? "VAU · Demo" : "VAU")
                    .font(.caption.bold().monospaced()).tracking(1)
                Spacer()
                Image(systemName: current ? "calendar.badge.checkmark" : "arrow.clockwise")
            }.foregroundStyle(accent).widgetAccentable()
            Spacer(minLength: 0)
            Text(current ? (vi ? "Đã hết lịch tuần này" : "No more classes this week")
                         : (vi ? "Mở VAU để cập nhật lịch" : "Open VAU to refresh your schedule"))
                .font(small ? .headline : .title3.bold()).lineLimit(3).minimumScaleFactor(0.8)
            routeLine.padding(.top, 4)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
