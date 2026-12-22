import Foundation

public struct PeriodClockSlot: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { period }

    public let period: Int
    public let startHour: Int
    public let startMinute: Int
    public let endHour: Int
    public let endMinute: Int

    public init(
        period: Int,
        startHour: Int,
        startMinute: Int,
        endHour: Int,
        endMinute: Int
    ) {
        self.period = period
        self.startHour = min(max(0, startHour), 23)
        self.startMinute = min(max(0, startMinute), 59)
        self.endHour = min(max(0, endHour), 23)
        self.endMinute = min(max(0, endMinute), 59)
    }

    public var startText: String {
        String(format: "%02d:%02d", startHour, startMinute)
    }

    public var endText: String {
        String(format: "%02d:%02d", endHour, endMinute)
    }

    public var startMinutesFromMidnight: Int {
        startHour * 60 + startMinute
    }

    public var endMinutesFromMidnight: Int {
        endHour * 60 + endMinute
    }
}

public struct PeriodClockSchedule: Codable, Hashable, Sendable {
    public let slots: [PeriodClockSlot]

    public init(slots: [PeriodClockSlot]) {
        self.slots = slots.sorted { $0.period < $1.period }
    }

    /// Editable fallback bell schedule used only when API payloads omit periodStartTime/periodEndTime.
    public static let defaultVAU = PeriodClockSchedule(slots: [
        PeriodClockSlot(period: 1, startHour: 7, startMinute: 0, endHour: 7, endMinute: 50),
        PeriodClockSlot(period: 2, startHour: 7, startMinute: 50, endHour: 8, endMinute: 40),
        PeriodClockSlot(period: 3, startHour: 8, startMinute: 50, endHour: 9, endMinute: 40),
        PeriodClockSlot(period: 4, startHour: 9, startMinute: 40, endHour: 10, endMinute: 30),
        PeriodClockSlot(period: 5, startHour: 10, startMinute: 40, endHour: 11, endMinute: 30),
        PeriodClockSlot(period: 6, startHour: 12, startMinute: 30, endHour: 13, endMinute: 20),
        PeriodClockSlot(period: 7, startHour: 13, startMinute: 20, endHour: 14, endMinute: 10),
        PeriodClockSlot(period: 8, startHour: 14, startMinute: 20, endHour: 15, endMinute: 10),
        PeriodClockSlot(period: 9, startHour: 15, startMinute: 10, endHour: 16, endMinute: 0),
        PeriodClockSlot(period: 10, startHour: 16, startMinute: 10, endHour: 17, endMinute: 0),
        PeriodClockSlot(period: 11, startHour: 17, startMinute: 30, endHour: 18, endMinute: 20),
        PeriodClockSlot(period: 12, startHour: 18, startMinute: 20, endHour: 19, endMinute: 10),
        PeriodClockSlot(period: 13, startHour: 19, startMinute: 20, endHour: 20, endMinute: 10),
        PeriodClockSlot(period: 14, startHour: 20, startMinute: 10, endHour: 21, endMinute: 0),
        PeriodClockSlot(period: 15, startHour: 21, startMinute: 0, endHour: 21, endMinute: 45),
    ])

    public func slot(for period: Int) -> PeriodClockSlot? {
        slots.first { $0.period == period }
    }

    public func updatingSlot(_ updated: PeriodClockSlot) -> PeriodClockSchedule {
        var next = slots.filter { $0.period != updated.period }
        next.append(updated)
        return PeriodClockSchedule(slots: next)
    }

    /// Exact fallback hour-to-period mapping observed in vau.ipa ExamRemoteDatasourceImpl._timeToPeriod.
    public static func examPeriod(forHour hour: Int) -> Int {
        if hour <= 7 { return 1 }
        if hour <= 16 { return hour - 6 }
        return 11
    }

    public static func examPeriodRange(
        start: Date,
        end: Date,
        calendar: Calendar = .current
    ) -> ClosedRange<Int> {
        let startHour = calendar.component(.hour, from: start)
        let adjustedEnd = end > start ? end.addingTimeInterval(-60) : end
        let endHour = calendar.component(.hour, from: adjustedEnd)
        let fromPeriod = examPeriod(forHour: startHour)
        let toPeriod = max(fromPeriod, examPeriod(forHour: endHour))
        return fromPeriod...toPeriod
    }

    public func resolveTimeInterval(
        for entry: ScheduleEntry,
        calendar: Calendar = .current
    ) -> DateInterval? {
        let startComponents = parseClockText(entry.startTimeText)
            ?? slot(for: entry.startPeriod).map { ($0.startHour, $0.startMinute) }
        let endComponents = parseClockText(entry.endTimeText)
            ?? slot(for: entry.endPeriod).map { ($0.endHour, $0.endMinute) }

        guard let startComponents, let endComponents else { return nil }

        let day = calendar.dateComponents([.year, .month, .day], from: entry.date)
        guard
            let startDate = calendar.date(from: DateComponents(
                year: day.year,
                month: day.month,
                day: day.day,
                hour: startComponents.hour,
                minute: startComponents.minute
            )),
            let endDate = calendar.date(from: DateComponents(
                year: day.year,
                month: day.month,
                day: day.day,
                hour: endComponents.hour,
                minute: endComponents.minute
            )),
            endDate >= startDate
        else {
            return nil
        }
        return DateInterval(start: startDate, end: endDate)
    }

    public func formattedTimeRange(for entry: ScheduleEntry) -> String? {
        let startText: String? = if let parsed = parseClockText(entry.startTimeText) {
            String(format: "%02d:%02d", parsed.hour, parsed.minute)
        } else {
            slot(for: entry.startPeriod)?.startText
        }

        let endText: String? = if let parsed = parseClockText(entry.endTimeText) {
            String(format: "%02d:%02d", parsed.hour, parsed.minute)
        } else {
            slot(for: entry.endPeriod)?.endText
        }

        guard let startText, let endText else { return nil }
        return "\(startText) - \(endText)"
    }

    private func parseClockText(_ raw: String?) -> (hour: Int, minute: Int)? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute)
        else {
            return nil
        }
        return (hour, minute)
    }
}

public enum LiveClassStatus: Equatable, Sendable {
    case ongoing(entry: ScheduleEntry, endsAt: Date, remainingSeconds: TimeInterval)
    case upcoming(entry: ScheduleEntry, startsAt: Date, remainingSeconds: TimeInterval)
    case finishedForDay(lastEntry: ScheduleEntry)
    case noClassesToday

    public static func evaluate(
        entries: [ScheduleEntry],
        at now: Date = Date(),
        schedule: PeriodClockSchedule = .defaultVAU,
        calendar: Calendar = .current
    ) -> LiveClassStatus {
        let resolved: [(entry: ScheduleEntry, interval: DateInterval)] = entries
            .filter { calendar.isDate($0.date, inSameDayAs: now) }
            .compactMap { entry in
                guard let interval = schedule.resolveTimeInterval(for: entry, calendar: calendar) else {
                    return nil
                }
                return (entry, interval)
            }
            .sorted { $0.interval.start < $1.interval.start }

        guard !resolved.isEmpty else {
            return .noClassesToday
        }

        if let current = resolved.first(where: { $0.interval.start <= now && now < $0.interval.end }) {
            return .ongoing(
                entry: current.entry,
                endsAt: current.interval.end,
                remainingSeconds: current.interval.end.timeIntervalSince(now)
            )
        }

        if let next = resolved.first(where: { $0.interval.start > now }) {
            return .upcoming(
                entry: next.entry,
                startsAt: next.interval.start,
                remainingSeconds: next.interval.start.timeIntervalSince(now)
            )
        }

        return .finishedForDay(lastEntry: resolved[resolved.count - 1].entry)
    }
}
