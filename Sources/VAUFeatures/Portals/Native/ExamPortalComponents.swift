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

// MARK: - Next exam

/// Same anatomy as the Home "next class" card, so an exam reads like any other
/// item on the student's day: status line, title, divider, time and room.
struct ExamNextCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let exam: ExamRegistrationItem?
    let language: AppLanguage
    let onFocusRoom: ((String) -> Void)?
    let onOpenSchedule: () -> Void

    private var isVI: Bool { language != .en }

    var body: some View {
        if let exam, let start = exam.resolvedStartDate() {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                card(exam, start: start, now: context.date)
            }
        } else {
            emptyCard
        }
    }

    private func card(_ exam: ExamRegistrationItem, start: Date, now: Date) -> some View {
        let end = ExamClock.endDate(for: exam)
        let ongoing = now >= start && end.map { now < $0 } == true
        let session = ExamPortalPresentation.sessionTypeLabel(exam.examSessionType, sitting: exam.sittingNumber, language: language)
        let label = [isVI ? (ongoing ? "Đang thi" : "Ca thi kế tiếp") : (ongoing ? "In progress" : "Next exam"), session]
            .compactMap { $0 }
            .joined(separator: " · ")
        let countdown = countdownText(start: start, end: end, now: now, ongoing: ongoing)
        let progress: Double? = {
            guard ongoing, let end else { return nil }
            let total = end.timeIntervalSince(start)
            guard total > 0 else { return nil }
            return min(max(now.timeIntervalSince(start) / total, 0), 1)
        }()
        let detail = [exam.examFormatTitle, exam.examPeriodName]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let statusNotice: (icon: String, text: String, color: Color)? = {
            guard let badge = ExamPortalPresentation.eligibilityBadge(for: exam, language: language, palette: palette) else {
                return nil
            }
            if exam.registrationApprovalStatus == .pending {
                return ("clock", badge.detail ?? badge.label, badge.color)
            }
            switch exam.eligibilityState {
            case .pendingReview:
                return ("clock", badge.detail ?? badge.label, badge.color)
            case .unpaidTuition, .banned:
                return ("exclamationmark.triangle", badge.label, badge.color)
            case .approved, .notApplicable:
                return nil
            }
        }()

        return VStack(spacing: 0) {
            Button(action: onOpenSchedule) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 6) {
                        VAUIcon(ongoing ? "waveform" : "doc.text")
                        Text(label)
                            .font(VAUType.footnoteMedium)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        Text(countdown)
                            .font(VAUType.code)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: countdown)
                    }
                    .foregroundStyle(palette.accentBlue)

                    Text(exam.courseSectionName)
                        .vauTextStyle(.title)
                        .foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)

                    if !detail.isEmpty {
                        Text(detail)
                            .font(VAUType.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                    }

                    if let statusNotice {
                        HStack(spacing: 6) {
                            Image(systemName: statusNotice.icon)
                                .font(.caption.weight(.semibold))
                            Text(statusNotice.text)
                                .font(VAUType.footnoteMedium)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(statusNotice.color)
                    }

                    if let progress {
                        ProgressView(value: progress)
                            .tint(palette.accentBlue)
                            .accessibilityLabel(Text(label))
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)

            Divider()
                .padding(.horizontal, 18)
                .padding(.vertical, 6)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    timeBlock(exam).fixedSize()
                    Spacer(minLength: 4)
                    actions(exam).fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    timeBlock(exam)
                    actions(exam)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 14)
        }
        .background(palette.surface, in: .rect(cornerRadius: 22))
    }

    private func timeBlock(_ exam: ExamRegistrationItem) -> some View {
        let range = ExamPortalPresentation.timeRange(start: exam.examStartTime, end: exam.examEndTime)
        let weekday = exam.examDate
            .flatMap { ExamSlotConflictChecker.vietnameseWeekday(isoDate: $0) }
            .map { CourseScheduleConflict.dayLabel($0, language: language) }
        let date = exam.examDate.map { ExamPortalPresentation.formatDate($0) }
        return VStack(alignment: .leading, spacing: 3) {
            if !range.isEmpty {
                Text(range)
                    .font(VAUType.codeLarge)
                    .foregroundStyle(palette.primaryInk)
            }
            Text([weekday, date].compactMap { $0 }.joined(separator: ", "))
                .font(VAUType.footnote)
                .foregroundStyle(palette.secondaryInk)
        }
    }

    private func actions(_ exam: ExamRegistrationItem) -> some View {
        let room = RoomCodeNormalizer.displayCode(for: exam.roomName) ?? exam.roomName
        let seat = exam.computerName.flatMap { $0.isEmpty ? nil : $0 }
        return HStack(spacing: 12) {
            if let seat {
                Text(isVI ? "Máy \(seat)" : "Seat \(seat)")
                    .font(VAUType.code)
                    .foregroundStyle(palette.accentCopper)
            }
            if let room, !room.isEmpty {
                Button {
                    onFocusRoom?(room)
                } label: {
                    Label(room, systemImage: "mappin")
                        .font(VAUType.codeLarge)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 44)
                        .background(palette.primaryInk, in: .rect(cornerRadius: 10))
                }
                .disabled(onFocusRoom == nil)
                .accessibilityHint(isVI ? "Chỉ đường đến phòng thi" : "Directions to the exam room")
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private var emptyCard: some View {
        HStack(spacing: 14) {
            VAUIcon("calendar", role: .row)
            VStack(alignment: .leading, spacing: 5) {
                Text(isVI ? "Chưa có ca thi sắp tới" : "No upcoming exams")
                    .font(VAUType.headline)
                    .foregroundStyle(palette.primaryInk)
                Text(isVI ? "Ca thi đã đăng ký sẽ hiện ở đây" : "Booked exams appear here")
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.secondaryInk)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(palette.surface, in: .rect(cornerRadius: 22))
    }

    private func countdownText(start: Date, end: Date?, now: Date, ongoing: Bool) -> String {
        if ongoing, let end {
            return LiveClassCountdownCard.formattedCountdown(
                remainingSeconds: end.timeIntervalSince(now),
                isOngoing: true,
                language: language
            )
        }
        let seconds = start.timeIntervalSince(now)
        if seconds < 86_400 {
            return LiveClassCountdownCard.formattedCountdown(
                remainingSeconds: max(60, seconds),
                isOngoing: false,
                language: language
            )
        }
        let hours = Int(seconds / 3600)
        let days = hours / 24
        let rest = hours % 24
        if rest == 0 || days >= 3 {
            return isVI ? "\(days) ngày" : "\(days)d"
        }
        return isVI ? "\(days) ngày \(rest)h" : "\(days)d \(rest)h"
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
        let statusBadge = ExamPortalPresentation.eligibilityBadge(for: exam, language: language, palette: palette)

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
                    if let statusBadge {
                        Text(statusBadge.label)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(statusBadge.color)
                            .lineLimit(1)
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
                if let detail = statusBadge?.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(statusBadge?.color ?? palette.secondaryInk)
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

// MARK: - Grouping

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

struct ExamMonthGroup: Identifiable {
    let key: String
    let exams: [ExamRegistrationItem]
    var id: String { key }

    func title(language: AppLanguage) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let month = Int(parts[1]) else { return key }
        if language == .en {
            let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            return "\(names[max(0, min(11, month - 1))]) \(parts[0])"
        }
        return "Tháng \(month) · \(parts[0])"
    }

    static func group(_ exams: [ExamRegistrationItem]) -> [ExamMonthGroup] {
        var order: [String] = []
        var map: [String: [ExamRegistrationItem]] = [:]
        for exam in exams {
            let key = String((exam.examDate ?? "").prefix(7))
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(exam)
        }
        return order.map { ExamMonthGroup(key: $0, exams: map[$0] ?? []) }
    }
}

// MARK: - Sitting legs

/// One exam sitting of a course: pending legs carry their approval cue, booked legs
/// carry their date, rebook/open legs surface action, closed legs step back.
struct ExamSittingLeg: View {
    @Environment(\.vauPalette) private var palette

    let period: ExamAvailablePeriodItem
    let language: AppLanguage

    private var isVI: Bool { language != .en }

    private enum State {
        case pending
        case booked
        case rebookRejected
        case rebookCancelled
        case open
        case rejected
        case cancelled
        case scheduled
        case closed
    }

    private var state: State {
        if period.isPendingApproval { return .pending }
        if period.hasActiveRegistration { return .booked }
        if period.canRebookAfterRejectionOrCancellation {
            return period.approvalStatus == .rejected ? .rebookRejected : .rebookCancelled
        }
        if period.canBookSlotNow { return .open }
        if period.approvalStatus == .rejected { return .rejected }
        if period.approvalStatus == .cancelled { return .cancelled }
        if let start = period.registrationStartDate, start > Date() { return .scheduled }
        return .closed
    }

    private var label: String {
        let base = ExamPortalPresentation.sessionTypeLabel(period.sessionType, sitting: nil, language: language)
            ?? period.examPeriodName
        if let sitting = period.sittingNumber, sitting > 1 {
            return "\(base) · L\(sitting)"
        }
        return base
    }

    private var statusTag: String? {
        switch state {
        case .pending: isVI ? "Chờ duyệt" : "Pending"
        case .rebookRejected: isVI ? "Từ chối" : "Rejected"
        case .rebookCancelled: isVI ? "Đã hủy" : "Cancelled"
        default: nil
        }
    }

    private var bookedTimeText: String? {
        guard let date = period.bookedDate else { return nil }
        let day = String(ExamPortalPresentation.formatDate(date).prefix(5))
        let time = period.bookedStartTime.map { " " + String($0.prefix(5)) } ?? ""
        return day + time
    }

    private var value: String {
        switch state {
        case .pending:
            return bookedTimeText ?? (isVI ? "Chờ duyệt" : "Pending")
        case .booked:
            return bookedTimeText ?? (isVI ? "Đã duyệt" : "Approved")
        case .rebookRejected, .rebookCancelled:
            return isVI ? "Đăng ký lại" : "Re-book"
        case .open:
            return period.registrationEndDate.map { ExamPortalPresentation.deadlineText($0, language: language) }
                ?? (isVI ? "Đang mở" : "Open")
        case .rejected:
            return isVI ? "Từ chối" : "Rejected"
        case .cancelled:
            return isVI ? "Đã hủy" : "Cancelled"
        case .scheduled:
            return period.registrationStartDate.map {
                (isVI ? "Mở " : "Opens ") + ExamPortalPresentation.formatShortDateTime($0)
            } ?? (isVI ? "Sắp mở" : "Soon")
        case .closed:
            return isVI ? "Đã đóng" : "Closed"
        }
    }

    var body: some View {
        let tint: Color = switch state {
        case .pending, .rebookCancelled, .cancelled: palette.warning
        case .booked: palette.accentBlue
        case .rebookRejected, .rejected: palette.danger
        case .open: palette.success
        case .scheduled: palette.secondaryInk
        case .closed: palette.tertiaryInk
        }
        let fill: Color = switch state {
        case .pending, .rebookCancelled: palette.subtleWarningFill
        case .booked: palette.subtleBlueFill
        case .rebookRejected: palette.subtleDangerFill
        case .open: palette.subtleSuccessFill
        case .rejected, .cancelled, .scheduled, .closed: palette.elevatedSurface
        }
        let borderColor: Color? = switch state {
        case .open: palette.success.opacity(0.45)
        case .pending: palette.warning.opacity(0.45)
        case .rebookRejected: palette.danger.opacity(0.45)
        case .rebookCancelled: palette.warning.opacity(0.45)
        default: nil
        }

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(tint).frame(width: 5, height: 5)
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let statusTag {
                    Text(statusTag)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                } else if state == .booked, period.approvalStatus == .approved || period.approvalStatus == .completed {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tint)
                }
            }
            Text(value)
                .font(VAUType.code)
                .foregroundStyle(state == .closed ? palette.tertiaryInk : palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: .rect(cornerRadius: 12))
        .overlay {
            if let borderColor {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
