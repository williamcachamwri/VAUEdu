import Foundation

/// Something already occupying the student's day: a lesson from the semester timetable
/// or an exam they have already booked.
public struct ExamBusyBlock: Hashable, Sendable, Identifiable {
    public enum Kind: String, Hashable, Sendable {
        case lesson
        case exam
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let date: String
    public let startMinutes: Int
    public let endMinutes: Int
    public let room: String?
    public let periodLabel: String?

    public init(
        id: String,
        kind: Kind,
        title: String,
        date: String,
        startMinutes: Int,
        endMinutes: Int,
        room: String? = nil,
        periodLabel: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.date = date
        self.startMinutes = startMinutes
        self.endMinutes = max(startMinutes, endMinutes)
        self.room = room
        self.periodLabel = periodLabel
    }

    public var timeText: String {
        "\(Self.clock(startMinutes))–\(Self.clock(endMinutes))"
    }

    public static func clock(_ minutes: Int) -> String {
        let m = max(0, minutes)
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

/// How an exam slot fits against the student's own day.
public enum ExamSlotFit: Hashable, Sendable {
    /// Nothing overlaps and nothing sits uncomfortably close.
    case free
    /// No overlap, but another commitment ends or starts within `gapMinutes`.
    case tight(ExamBusyBlock, gapMinutes: Int)
    /// One or more commitments overlap the slot.
    case conflict([ExamBusyBlock])
    /// The timetable could not be checked, so absence of conflicts proves nothing.
    case unknown

    public var isConflict: Bool {
        if case .conflict = self { return true }
        return false
    }
}

public enum ExamSlotConflictChecker {
    /// Less than this between two commitments leaves no time to change rooms.
    public static let tightGapMinutes = 20

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return calendar
    }()

    /// Accepts `07:30`, `07:30:00` and `2026-12-31T07:30:00`.
    public static func minutes(fromClock raw: String?) -> Int? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if let t = text.firstIndex(of: "T") {
            text = String(text[text.index(after: t)...])
        }
        let parts = text.split(separator: ":")
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1].prefix(2)),
              (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        return hour * 60 + minute
    }

    /// Vietnamese weekday numbering used by the portal: Monday = 2 … Saturday = 7, Sunday = 8.
    public static func vietnameseWeekday(isoDate: String) -> Int? {
        let parts = isoDate.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 ? 8 : weekday
    }

    /// Everything the student is already committed to on `isoDate`.
    ///
    /// A semester block repeats weekly on `dayOfWeek` between `startDate` and `endDate`.
    /// The registration being booked is excluded so re-booking never flags itself.
    public static func busyBlocks(
        on isoDate: String,
        classBlocks: [SemesterScheduleBlock],
        registeredExams: [ExamRegistrationItem],
        bells: PeriodClockSchedule,
        excludingExamPeriodID: String? = nil,
        excludingCourseSectionID: String? = nil
    ) -> [ExamBusyBlock] {
        let day = String(isoDate.prefix(10))
        guard day.count == 10 else { return [] }
        let weekday = vietnameseWeekday(isoDate: day)

        var result: [ExamBusyBlock] = []
        var seen = Set<String>()

        for block in classBlocks where block.isClassSchedule && block.periodFrom > 0 {
            guard block.dayOfWeek == weekday else { continue }
            let start = String(block.startDate.prefix(10))
            let end = String((block.endDate.isEmpty ? block.startDate : block.endDate).prefix(10))
            guard start.count == 10, end.count == 10, start <= day, day <= end else { continue }
            guard let first = bells.slot(for: block.periodFrom),
                  let last = bells.slot(for: max(block.periodFrom, block.periodTo))
            else { continue }

            let key = "\(block.classGroupCode)|\(block.periodFrom)|\(block.periodTo)"
            guard seen.insert(key).inserted else { continue }

            let periods = block.periodFrom == block.periodTo
                ? "T\(block.periodFrom)"
                : "T\(block.periodFrom)–\(block.periodTo)"
            result.append(
                ExamBusyBlock(
                    id: "lesson-\(key)-\(day)",
                    kind: .lesson,
                    title: block.subjectName,
                    date: day,
                    startMinutes: first.startMinutesFromMidnight,
                    endMinutes: last.endMinutesFromMidnight,
                    room: block.displayRoomCode ?? block.roomName ?? block.roomCode,
                    periodLabel: periods
                )
            )
        }

        for exam in registeredExams {
            guard let date = exam.examDate, String(date.prefix(10)) == day else { continue }
            if let excludingExamPeriodID, let excludingCourseSectionID,
               exam.examPeriodID == excludingExamPeriodID,
               exam.courseSectionID == excludingCourseSectionID {
                continue
            }
            guard let start = minutes(fromClock: exam.examStartTime) else { continue }
            let end = minutes(fromClock: exam.examEndTime)
                ?? start + max(15, exam.examDurationMinutes ?? 60)

            let key = "exam|\(exam.id)"
            guard seen.insert(key).inserted else { continue }
            result.append(
                ExamBusyBlock(
                    id: key,
                    kind: .exam,
                    title: exam.courseSectionName,
                    date: day,
                    startMinutes: start,
                    endMinutes: end,
                    room: exam.roomName.flatMap { RoomCodeNormalizer.displayCode(for: $0) ?? $0 },
                    periodLabel: nil
                )
            )
        }

        return result.sorted { lhs, rhs in
            lhs.startMinutes != rhs.startMinutes ? lhs.startMinutes < rhs.startMinutes : lhs.title < rhs.title
        }
    }

    /// Classifies one exam slot against the day's commitments.
    public static func evaluate(
        slotStart: String,
        slotEnd: String,
        busy: [ExamBusyBlock],
        scheduleVerified: Bool = true
    ) -> ExamSlotFit {
        guard let start = minutes(fromClock: slotStart) else {
            return scheduleVerified ? .free : .unknown
        }
        let end = max(start + 1, minutes(fromClock: slotEnd) ?? start + 60)

        let overlapping = busy.filter { $0.startMinutes < end && start < $0.endMinutes }
        if !overlapping.isEmpty {
            return .conflict(overlapping)
        }

        var closest: (block: ExamBusyBlock, gap: Int)?
        for block in busy {
            let gap = block.endMinutes <= start ? start - block.endMinutes : block.startMinutes - end
            guard gap >= 0, gap < tightGapMinutes else { continue }
            if closest == nil || gap < closest!.gap {
                closest = (block, gap)
            }
        }
        if let closest {
            return .tight(closest.block, gapMinutes: closest.gap)
        }
        return scheduleVerified ? .free : .unknown
    }
}
