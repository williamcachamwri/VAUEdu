import SwiftUI
import VAUCore
import VAUDesignSystem

// MARK: - Shared time helpers

enum ExamClock {
    static func endDate(for exam: ExamRegistrationItem) -> Date? {
        guard let start = exam.resolvedStartDate() else { return nil }
        if let s = ExamSlotConflictChecker.minutes(fromClock: exam.examStartTime),
           let e = ExamSlotConflictChecker.minutes(fromClock: exam.examEndTime), e > s {
            return start.addingTimeInterval(TimeInterval((e - s) * 60))
        }
        return start.addingTimeInterval(TimeInterval(max(15, exam.examDurationMinutes ?? 60) * 60))
    }

    static func durationMinutes(for exam: ExamRegistrationItem) -> Int? {
        if let s = ExamSlotConflictChecker.minutes(fromClock: exam.examStartTime),
           let e = ExamSlotConflictChecker.minutes(fromClock: exam.examEndTime), e > s {
            return e - s
        }
        return exam.examDurationMinutes
    }

    /// The soonest exam that has not finished yet.
    static func nextExam(in registrations: [ExamRegistrationItem], now: Date = Date()) -> ExamRegistrationItem? {
        registrations
            .filter { !$0.isCompletedSession }
            .compactMap { exam -> (ExamRegistrationItem, Date)? in
                guard let start = exam.resolvedStartDate(),
                      let end = endDate(for: exam), end > now
                else { return nil }
                return (exam, start)
            }
            .min { $0.1 < $1.1 }?
            .0
    }

    static func countdown(to start: Date, end: Date?, now: Date, language: AppLanguage) -> String {
        let isVI = language != .en
        if now >= start {
            if let end, now < end { return isVI ? "Đang thi" : "In progress" }
            return isVI ? "Đã kết thúc" : "Finished"
        }
        let minutes = Int(start.timeIntervalSince(now) / 60)
        if minutes < 60 { return isVI ? "còn \(max(1, minutes)) phút" : "in \(max(1, minutes)) min" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            if rest == 0 { return isVI ? "còn \(hours) giờ" : "in \(hours)h" }
            return isVI ? "còn \(hours) giờ \(rest) phút" : "in \(hours)h \(rest)m"
        }
        let days = hours / 24
        let restHours = hours % 24
        if days < 3, restHours > 0 {
            return isVI ? "còn \(days) ngày \(restHours) giờ" : "in \(days)d \(restHours)h"
        }
        return isVI ? "còn \(days) ngày" : "in \(days) days"
    }

    static func relativeDay(isoDate: String, now: Date = Date(), language: AppLanguage) -> String? {
        let isVI = language != .en
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let parts = isoDate.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        switch days {
        case 0: return isVI ? "Hôm nay" : "Today"
        case 1: return isVI ? "Ngày mai" : "Tomorrow"
        case 2...30: return isVI ? "\(days) ngày nữa" : "In \(days) days"
        default: return nil
        }
    }

    static func dateParts(_ isoDate: String, language: AppLanguage) -> (weekday: String, day: String, month: String) {
        let parts = isoDate.prefix(10).split(separator: "-")
        let weekday = ExamSlotConflictChecker.vietnameseWeekday(isoDate: isoDate)
            .map { CourseScheduleConflict.shortDayLabel($0, language: language) } ?? ""
        guard parts.count == 3 else { return (weekday, "—", "") }
        return (weekday, String(parts[2]), String(parts[1]))
    }
}

// MARK: - Next exam boarding pass

/// The one exam that matters right now, printed like a boarding pass.
struct ExamNextFlightCard: View {
    @Environment(\.vauPalette) private var palette

    let exam: ExamRegistrationItem?
    let language: AppLanguage
    let onFocusRoom: ((String) -> Void)?

    private var isVI: Bool { language != .en }

    var body: some View {
        if let exam, let start = exam.resolvedStartDate() {
            pass(exam, start: start)
        } else {
            emptyStrip
        }
    }

    private var emptyStrip: some View {
        HStack(spacing: 12) {
            Image(systemName: "airplane.circle")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(palette.tertiaryInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(isVI ? "Chưa có ca thi sắp tới" : "No upcoming exams")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                Text(isVI ? "Ca thi bạn đăng ký sẽ hiện ở đây, kèm phòng và số máy." : "Booked exams show up here with room and seat.")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryInk)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func pass(_ exam: ExamRegistrationItem, start: Date) -> some View {
        let end = ExamClock.endDate(for: exam)
        let date = exam.examDate ?? ""
        let parts = ExamClock.dateParts(date, language: language)
        let room = RoomCodeNormalizer.displayCode(for: exam.roomName) ?? exam.roomName
        let seat = exam.computerName.flatMap { $0.isEmpty ? nil : $0 }
        let session = ExamPortalPresentation.sessionTypeLabel(exam.examSessionType, sitting: exam.sittingNumber, language: language)
        let startText = String((exam.examStartTime ?? "").prefix(5))
        let endText = String((exam.examEndTime ?? "").prefix(5))
        let ink = Color.white
        let muted = Color.white.opacity(0.62)

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text(isVI ? "CA THI KẾ TIẾP" : "NEXT EXAM")
                        .font(.caption2.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(muted)
                    Spacer(minLength: 8)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(ExamClock.countdown(to: start, end: end, now: context.date, language: language))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.14), in: Capsule())
                            .contentTransition(.numericText(countsDown: true))
                    }
                }

                Text(exam.courseSectionName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(startText.isEmpty ? "--:--" : startText)
                            .font(.system(size: 42, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ink)
                        Text(
                            [
                                "\(parts.weekday) \(parts.day)/\(parts.month)",
                                endText.isEmpty ? nil : (isVI ? "đến \(endText)" : "until \(endText)"),
                            ]
                            .compactMap { $0 }
                            .joined(separator: " · ")
                        )
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(muted)
                    }
                    Spacer(minLength: 8)
                    if let room, !room.isEmpty {
                        Button {
                            onFocusRoom?(room)
                        } label: {
                            VStack(alignment: .trailing, spacing: 2) {
                                HStack(spacing: 3) {
                                    Text(isVI ? "PHÒNG" : "ROOM")
                                    Image(systemName: "arrow.up.right")
                                }
                                .font(.caption2.weight(.bold))
                                .tracking(1)
                                .foregroundStyle(muted)
                                Text(room)
                                    .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(ink)
                            }
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(onFocusRoom == nil || room.localizedCaseInsensitiveContains("online"))
                        .accessibilityLabel(isVI ? "Chỉ đường đến phòng \(room)" : "Directions to room \(room)")
                    }
                }
            }
            .padding(20)

            ExamPerforation(color: palette.canvas)
                .frame(height: 16)

            HStack(alignment: .top, spacing: 0) {
                stubField(isVI ? "MÁY" : "SEAT", seat ?? "—", accent: seat != nil)
                stubField(isVI ? "LOẠI" : "TYPE", session ?? "—")
                stubField(isVI ? "HÌNH THỨC" : "FORMAT", shortFormat(exam) ?? "—")
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 18)
        }
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [PassPrint.blue.opacity(0.92), PassPrint.blue, PassPrint.navy],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func stubField(_ label: String, _ value: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.bold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(accent ? PassPrint.signal : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shortFormat(_ exam: ExamRegistrationItem) -> String? {
        switch exam.examFormat?.uppercased() {
        case "MCQ_ONLINE": return isVI ? "Trắc nghiệm máy" : "Online MCQ"
        case "ESSAY", "WRITTEN": return isVI ? "Tự luận" : "Written"
        case "ORAL": return isVI ? "Vấn đáp" : "Oral"
        case "PRACTICE", "PRACTICAL": return isVI ? "Thực hành" : "Practical"
        default:
            return exam.examFormatTitle ?? exam.examFormat
        }
    }
}

/// Dashed tear line with half-moon notches cut out of both edges.
struct ExamPerforation: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let y = size.height / 2
            var line = Path()
            line.move(to: CGPoint(x: 14, y: y))
            line.addLine(to: CGPoint(x: size.width - 14, y: y))
            context.stroke(line, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
            for x in [CGFloat(0), size.width] {
                context.fill(Path(ellipseIn: CGRect(x: x - 9, y: y - 9, width: 18, height: 18)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Tab bar with live counts

struct ExamPortalTabBar: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    @Binding var tab: ExamPortalTab
    let upcomingCount: Int
    let openCount: Int
    let scoreCount: Int
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ExamPortalTab.allCases, id: \.self) { item in
                let active = tab == item
                Button {
                    withAnimation(reduceMotion ? nil : VAUAnimation.snappy) { tab = item }
                } label: {
                    HStack(spacing: 6) {
                        Text(title(item))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        badge(for: item, active: active)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background {
                        if active {
                            Capsule()
                                .fill(palette.primaryInk)
                                .matchedGeometryEffect(id: "exam-tab", in: selection)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(palette.surface, in: Capsule())
    }

    private func title(_ item: ExamPortalTab) -> String {
        let isVI = language != .en
        switch item {
        case .schedule: return isVI ? "Lịch thi" : "Exams"
        case .register: return isVI ? "Đăng ký" : "Register"
        case .results: return isVI ? "Điểm" : "Scores"
        }
    }

    @ViewBuilder
    private func badge(for item: ExamPortalTab, active: Bool) -> some View {
        let count: Int = switch item {
        case .schedule: upcomingCount
        case .register: openCount
        case .results: scoreCount
        }
        if item == .register, openCount > 0 {
            HStack(spacing: 3) {
                Circle().fill(palette.accentCopper).frame(width: 6, height: 6)
                Text("\(count)").monospacedDigit()
            }
            .foregroundStyle(active ? palette.canvas : palette.accentCopper)
        } else if count > 0 {
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(active ? palette.canvas.opacity(0.65) : palette.tertiaryInk)
        }
    }
}

// MARK: - Schedule ticket rows

struct ExamTicketRow: View {
    @Environment(\.vauPalette) private var palette

    let exam: ExamRegistrationItem
    let language: AppLanguage
    let onFocusRoom: ((String) -> Void)?

    private var isVI: Bool { language != .en }

    var body: some View {
        let isFinal = exam.examSessionType?.uppercased() == "FINAL"
        let tone = isFinal ? palette.accentCopper : palette.accentBlue
        let room = RoomCodeNormalizer.displayCode(for: exam.roomName) ?? exam.roomName
        let seat = exam.computerName.flatMap { $0.isEmpty ? nil : $0 }
        let duration = ExamClock.durationMinutes(for: exam)

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(String((exam.examStartTime ?? "--:--").prefix(5)))
                    .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                if let end = exam.examEndTime, !end.isEmpty {
                    Text(String(end.prefix(5)))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                }
                if let duration, duration > 0 {
                    Text(isVI ? "\(duration) phút" : "\(duration) min")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.tertiaryInk)
                        .padding(.top, 2)
                }
            }
            .frame(width: 62, alignment: .leading)
            .padding(.leading, 14)
            .padding(.vertical, 14)

            ExamTicketSeam(canvas: palette.canvas, ink: palette.hairline)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let session = ExamPortalPresentation.sessionTypeLabel(exam.examSessionType, sitting: exam.sittingNumber, language: language) {
                        Text(session)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tone)
                    }
                    Spacer(minLength: 4)
                    if !exam.canExam && !exam.isCompletedSession {
                        Text(isVI ? "Chưa đủ ĐK" : "Not eligible")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(palette.danger)
                    }
                }

                Text(exam.courseSectionName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    if let room, !room.isEmpty {
                        Button {
                            onFocusRoom?(room)
                        } label: {
                            Label(room, systemImage: "mappin.and.ellipse")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accentBlue)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(palette.subtleBlueFill, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(onFocusRoom == nil)
                    }
                    if let seat {
                        Label(isVI ? "Máy \(seat)" : "Seat \(seat)", systemImage: "desktopcomputer")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.accentCopper)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.subtleCopperFill, in: Capsule())
                    }
                    Spacer(minLength: 0)
                }

                if let format = exam.examFormatTitle, !format.isEmpty {
                    Text(format)
                        .font(.caption2)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                }
                if let note = exam.note ?? exam.documentNote, !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !exam.canExam, let reason = exam.canExamReason, !reason.isEmpty {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 14)
            .padding(.trailing, 14)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct ExamTicketSeam: View {
    let canvas: Color
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let x = size.width / 2
            var line = Path()
            line.move(to: CGPoint(x: x, y: 8))
            line.addLine(to: CGPoint(x: x, y: size.height - 8))
            context.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            for y in [CGFloat(0), size.height] {
                context.fill(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)), with: .color(canvas))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Date column for the exam timeline.
struct ExamDayStamp: View {
    @Environment(\.vauPalette) private var palette

    let isoDate: String
    let language: AppLanguage
    var dimmed = false

    var body: some View {
        let parts = ExamClock.dateParts(isoDate, language: language)
        VStack(spacing: 1) {
            Text(parts.weekday)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.secondaryInk)
            Text(parts.day)
                .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(dimmed ? palette.tertiaryInk : palette.primaryInk)
            Text(language == .en ? parts.month : "Th\(parts.month)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.tertiaryInk)
            if !dimmed, let relative = ExamClock.relativeDay(isoDate: isoDate, language: language) {
                Text(relative)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(palette.accentBlue)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
        }
        .frame(width: 46)
    }
}

// MARK: - Scores

struct ExamScoreDial: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let score: Double?
    let letter: String?
    var size: CGFloat = 56

    @State private var drawn = false

    var body: some View {
        let value = score ?? 0
        let tint: Color = score == nil ? palette.tertiaryInk : (value >= 5 ? palette.success : palette.danger)
        ZStack {
            Circle()
                .stroke(palette.elevatedSurface, lineWidth: 4)
            Circle()
                .trim(from: 0, to: drawn ? min(max(value / 10, 0), 1) : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(score.map { String(format: "%.1f", $0) } ?? "—")
                    .font(.system(size: size * 0.32, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                if let letter, !letter.isEmpty {
                    Text(letter)
                        .font(.system(size: size * 0.18, weight: .bold))
                        .foregroundStyle(tint)
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.8).delay(0.1)) { drawn = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { String(format: "%.1f", $0) } ?? "—")
    }
}

// MARK: - Grouping & score rail

struct ExamDayGroup: Identifiable {
    let date: String
    let exams: [ExamRegistrationItem]
    var id: String { date }

    static func group(_ exams: [ExamRegistrationItem]) -> [ExamDayGroup] {
        var order: [String] = []
        var map: [String: [ExamRegistrationItem]] = [:]
        for exam in exams {
            let day = String((exam.examDate ?? "").prefix(10))
            if map[day] == nil { order.append(day) }
            map[day, default: []].append(exam)
        }
        return order.map { ExamDayGroup(date: $0, exams: map[$0] ?? []) }
    }
}

/// Every score as a dot on a 0–10 line, with the 5.0 pass mark drawn in.
struct ExamScoreRail: View {
    @Environment(\.vauPalette) private var palette

    let scores: [Double]

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.elevatedSurface)
                        .frame(height: 6)
                    Capsule()
                        .fill(palette.danger.opacity(0.18))
                        .frame(width: w * 0.5, height: 6)
                    Rectangle()
                        .fill(palette.secondaryInk.opacity(0.5))
                        .frame(width: 1, height: 14)
                        .offset(x: w * 0.5)
                    ForEach(Array(scores.enumerated()), id: \.offset) { _, score in
                        Circle()
                            .fill(score >= 5 ? palette.success : palette.danger)
                            .overlay(Circle().stroke(palette.surface, lineWidth: 1.5))
                            .frame(width: 10, height: 10)
                            .offset(x: w * min(max(score / 10, 0), 1) - 5)
                    }
                }
                .frame(height: 14)
            }
            .frame(height: 14)

            HStack {
                Text("0")
                Spacer()
                Text("5")
                Spacer()
                Text("10")
            }
            .font(.system(size: 9, weight: .medium).monospacedDigit())
            .foregroundStyle(palette.tertiaryInk)
        }
        .accessibilityHidden(true)
    }
}
