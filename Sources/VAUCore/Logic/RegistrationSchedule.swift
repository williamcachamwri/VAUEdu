import Foundation

public extension SVEnrolledCourse {
    /// The portal appends a two-digit section number to the ten-digit course code.
    var courseCode: String {
        let code = String(classCode.prefix { !$0.isWhitespace })
        return code.count == 12 && code.allSatisfy(\.isNumber) ? String(code.prefix(10)) : code
    }
}

public extension SVEnrollmentSummary {
    func enrollment(for code: String) -> SVEnrolledCourse? {
        guard !code.isEmpty else { return nil }
        return courses.first { $0.courseCode == code || $0.classCode == code }
    }
}

public extension SVScheduleSlot {
    func weeklyEntry(id: String, classCode: String, title: String, preview: Bool = false) -> WeeklyGridEntry? {
        guard let dayOfWeek, (2...8).contains(dayOfWeek), let startPeriod, startPeriod > 0 else { return nil }
        let online = [room, building, sessionType].compactMap { $0 }.contains {
            $0.localizedCaseInsensitiveContains("online") || $0.localizedCaseInsensitiveContains("trực tuyến")
        }
        let practice = sessionType.lowercased() == "th" || sessionType.localizedCaseInsensitiveContains("thực hành")
            || sessionType.localizedCaseInsensitiveContains("practice")
        return WeeklyGridEntry(
            id: id, courseClassCode: classCode, title: title, dayOfWeek: dayOfWeek,
            sessionBand: .from(startPeriod: startPeriod), startPeriod: startPeriod, endPeriod: endPeriod ?? startPeriod,
            visualKind: online ? .online : (practice ? .practice : .theory), practiceGroup: practiceGroup,
            roomName: room?.isEmpty == false ? room : building, lecturerName: lecturer,
            startDate: RegistrationWeek.isoDate(startDate), endDate: RegistrationWeek.isoDate(endDate),
            isPreview: preview
        )
    }
}

/// A teaching week starts on Monday in Vietnam, regardless of the device locale.
public struct RegistrationWeek: Equatable, Sendable {
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        calendar.firstWeekday = 2
        return calendar
    }()

    public let monday: Date

    public init(containing date: Date) {
        let calendar = Self.calendar
        let offset = (calendar.component(.weekday, from: date) + 5) % 7
        monday = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: date))!
    }

    public func date(_ day: Int) -> Date {
        Self.calendar.date(byAdding: .day, value: day - 2, to: monday)!
    }

    public func advanced(by weeks: Int) -> Self {
        Self(containing: date(2 + 7 * weeks))
    }

    static func isoDate(_ value: String?) -> String? {
        guard let value else { return nil }
        let parts = value.prefix(10).split { $0 == "/" || $0 == "-" }
        guard parts.count == 3 else { return nil }
        if parts[0].count == 4 { return parts.joined(separator: "-") }
        return parts.reversed().joined(separator: "-")
    }

    public static func date(from iso: String?) -> Date? {
        guard let iso else { return nil }
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, parts[0] > 1900 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func initial(for entries: [WeeklyGridEntry], today: Date = .now) -> Self {
        let preview = entries.filter(\.isPreview)
        let source = preview.isEmpty ? entries : preview
        let current = Self(containing: today)
        if source.contains(where: current.contains) { return current }
        let starts = source.compactMap { date(from: $0.startDate) }
        let ends = source.compactMap { date(from: $0.endDate ?? $0.startDate) }
        return Self(containing: starts.filter { $0 > today }.min() ?? ends.max() ?? today)
    }

    public func contains(_ entry: WeeklyGridEntry) -> Bool {
        guard let start = Self.date(from: entry.startDate) else { return true }
        let occurrence = date(entry.dayOfWeek)
        return occurrence >= start && occurrence <= (Self.date(from: entry.endDate) ?? start)
    }

    public func sessions(in entries: [WeeklyGridEntry]) -> [WeeklyGridEntry] {
        let active = entries.filter(contains)
        return active.map { entry in
            let conflicts = active.filter {
                $0.id != entry.id && $0.courseClassCode != entry.courseClassCode &&
                $0.dayOfWeek == entry.dayOfWeek && $0.startPeriod <= entry.endPeriod && entry.startPeriod <= $0.endPeriod
            }
            var copy = entry
            copy.conflictsWithTitles = Set(conflicts.map(\.title)).sorted()
            return copy
        }.sorted { ($0.dayOfWeek, $0.startPeriod, $0.title) < ($1.dayOfWeek, $1.startPeriod, $1.title) }
    }
}
