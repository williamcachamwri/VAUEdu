import Foundation

/// A week of classroom information, with no account, credentials, student ID or exam seat.
public struct WidgetAgenda: Codable, Equatable, Sendable {
    public static let kind = "VAUClassSchedule"

    public struct Class: Codable, Equatable, Sendable {
        public let subject: String
        public let room: String?
        public let start: Date
        public let end: Date
        public let isExam: Bool
    }

    public let language: AppLanguage
    public let expiresAt: Date
    public let classes: [Class]
    public let demo: Bool

    public init(entries: [ScheduleEntry], bells: PeriodClockSchedule, language: AppLanguage,
                demo: Bool, date: Date, calendar: Calendar = .current) {
        self.language = language
        self.demo = demo
        var week = calendar
        week.firstWeekday = 2
        let cutoff = week.dateInterval(of: .weekOfYear, for: date)?.end ?? date
        expiresAt = cutoff
        let start = week.startOfDay(for: date)
        classes = entries.compactMap { entry -> Class? in
            guard let slot = bells.resolveTimeInterval(for: entry, calendar: week),
                  slot.duration > 0, slot.start >= start, slot.start < cutoff else { return nil }
            return Class(subject: entry.subjectName, room: entry.roomCode, start: slot.start,
                         end: slot.end, isExam: entry.kind.isExam)
        }.sorted { $0.start < $1.start }.prefix(48).map { $0 }
    }

    public func remaining(at date: Date) -> [Class] {
        guard date < expiresAt else { return [] }
        return classes.filter { $0.end > date }
    }

    /// WidgetKit can advance between classes even if the app is suspended.
    public func refreshDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        guard now < expiresAt else { return [now] }
        var dates: Set<Date> = [now, expiresAt]
        for item in classes {
            for date in [calendar.startOfDay(for: item.start), item.start, item.end]
            where date > now && date < expiresAt {
                dates.insert(date)
            }
        }
        return dates.sorted()
    }
}
