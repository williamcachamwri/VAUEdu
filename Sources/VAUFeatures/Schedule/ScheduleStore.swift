import Foundation
import Observation
import os
import VAUCore
import VAUNetworking
import VAUStorage

@Observable
public final class ScheduleStore {
    public enum ViewMode: String, CaseIterable, Hashable, Sendable {
        case week
        case month
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "ScheduleStore"
    )

    public static var academicCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = .current
        return calendar
    }

    public var viewMode: ViewMode = .week
    public private(set) var semesters: [SemesterInfo] = []
    public private(set) var selectedSemester: SemesterInfo?
    public private(set) var selectedDate: Date
    public private(set) var displayedMonth: Date
    public private(set) var entries: [ScheduleEntry] = [] {
        didSet { days = Self.index(entries, calendar: calendar) }
    }
    private var days: [Date: Day] = [:]
    private(set) var widgetUpdate: Date?
    public private(set) var staleCachedAt: Date?
    public private(set) var isLoading: Bool = false
    public private(set) var isRefreshing: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var scheduledRemindersCount: Int = 0
    public private(set) var remindersSyncError: String?

    public let calendar: Calendar
    // Older responses must never replace a more recent swipe or repopulate a reset store.
    @ObservationIgnored private var loadRevision = 0
    private(set) var isChangingRange = false
    private var isUsingExplicitSemester: Bool = false
    private var cachedLessons: [ScheduleEntry] = []
    private var cachedExams: [ScheduleEntry] = []

    public init(
        referenceDate: Date = Date(),
        calendar: Calendar = ScheduleStore.academicCalendar
    ) {
        self.calendar = calendar
        let normalized = calendar.startOfDay(for: referenceDate)
        self.selectedDate = normalized
        self.displayedMonth = Self.startOfMonth(for: normalized, calendar: calendar)
    }

    public func loadInitial(
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        loadRevision &+= 1
        let revision = loadRevision
        isLoading = entries.isEmpty && semesters.isEmpty
        isRefreshing = false
        isChangingRange = false
        defer { if revision == loadRevision { isLoading = false } }
        let anchor = selectedDate
        let monthly = viewMode == .month

        async let semestersOutcome = capture { try await repository.fetchSemesters() }
        async let lessonsOutcome = capture {
            try await repository.fetchWeeklySchedule(
                date: anchor,
                isMonthly: monthly,
                language: language
            )
        }
        async let examsOutcome = capture { try await repository.fetchExamSchedule() }

        let semResult = await semestersOutcome
        let lesResult = await lessonsOutcome
        let exResult = await examsOutcome
        guard revision == loadRevision else { return }

        var staleDates: [Date] = []
        var succeeded = 0

        if case let .success(envelope) = semResult {
            semesters = envelope.value
            if selectedSemester == nil {
                selectedSemester = envelope.value.first(where: \.isActive) ?? envelope.value.first
            }
            succeeded += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        var scheduleUpdated = false

        if case let .success(envelope) = lesResult {
            cachedLessons = envelope.value
            scheduleUpdated = true
            succeeded += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if case let .success(envelope) = exResult {
            cachedExams = envelope.value
            scheduleUpdated = true
            succeeded += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if succeeded == 0 {
            Self.logger.error("Initial schedule load failed across all endpoints")
            if entries.isEmpty {
                errorMessage = L10n.string("errors.load_failed", language: language)
            }
            return
        }

        if scheduleUpdated {
            entries = ScheduleEndpoints.mergeSchedule(lessons: cachedLessons, exams: cachedExams)
            if case .success = lesResult, calendar.isDate(selectedDate, equalTo: now, toGranularity: .weekOfYear) {
                widgetUpdate = now
            }
        }
        staleCachedAt = staleDates.min()
        errorMessage = nil

        await syncReminders(
            enabled: remindersEnabled,
            leadMinutes: leadMinutes,
            bellSchedule: bellSchedule,
            platformBridge: platformBridge,
            now: now
        )
    }

    public func reloadSchedule(
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        isRefresh: Bool = false,
        now: Date = Date()
    ) async {
        loadRevision &+= 1
        let revision = loadRevision
        let monthly = viewMode == .month
        isRefreshing = isRefresh
        isChangingRange = !isRefresh
        isLoading = false
        defer {
            if revision == loadRevision {
                isRefreshing = false
                isChangingRange = false
            }
        }

        let anchorDate = viewMode == .month ? displayedMonth : selectedDate
        let semesterToFetch = isUsingExplicitSemester ? selectedSemester : nil

        async let lessonsOutcome: Result<CacheEnvelope<[ScheduleEntry]>, Error> = capture {
            if let semesterToFetch {
                return try await repository.fetchSemesterSchedule(semesterID: semesterToFetch.id)
            }
            return try await repository.fetchWeeklySchedule(
                date: anchorDate,
                isMonthly: monthly,
                language: language
            )
        }
        async let examsOutcome = capture { try await repository.fetchExamSchedule() }

        let lesResult = await lessonsOutcome
        let exResult = await examsOutcome
        guard revision == loadRevision else { return }

        var staleDates: [Date] = []
        var succeeded = 0

        if case let .success(envelope) = lesResult {
            cachedLessons = envelope.value
            succeeded += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if case let .success(envelope) = exResult {
            cachedExams = envelope.value
            succeeded += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        guard succeeded > 0 else {
            Self.logger.error("Schedule reload failed")
            if entries.isEmpty {
                errorMessage = L10n.string("errors.load_failed", language: language)
            }
            return
        }

        entries = ScheduleEndpoints.mergeSchedule(lessons: cachedLessons, exams: cachedExams)
        if case .success = lesResult, semesterToFetch == nil, viewMode == .week,
           calendar.isDate(anchorDate, equalTo: now, toGranularity: .weekOfYear) {
            widgetUpdate = now
        }
        staleCachedAt = staleDates.min()
        errorMessage = nil

        await syncReminders(
            enabled: remindersEnabled,
            leadMinutes: leadMinutes,
            bellSchedule: bellSchedule,
            platformBridge: platformBridge,
            now: now
        )
    }

    public func setViewMode(
        _ mode: ViewMode,
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        guard viewMode != mode else { return }
        viewMode = mode
        if mode == .month {
            displayedMonth = Self.startOfMonth(for: selectedDate, calendar: calendar)
        }
        await reloadSchedule(
            repository: repository,
            language: language,
            bellSchedule: bellSchedule,
            remindersEnabled: remindersEnabled,
            leadMinutes: leadMinutes,
            platformBridge: platformBridge,
            now: now
        )
    }

    public func selectDate(
        _ date: Date,
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        let normalized = calendar.startOfDay(for: date)
        let crossedWeek = !calendar.isDate(normalized, equalTo: selectedDate, toGranularity: .weekOfYear)
        let crossedMonth = !calendar.isDate(normalized, equalTo: displayedMonth, toGranularity: .month)

        selectedDate = normalized
        displayedMonth = Self.startOfMonth(for: normalized, calendar: calendar)

        let needsFetch = !isUsingExplicitSemester
            && ((viewMode == .week && crossedWeek) || (viewMode == .month && crossedMonth))

        if needsFetch {
            await reloadSchedule(
                repository: repository,
                language: language,
                bellSchedule: bellSchedule,
                remindersEnabled: remindersEnabled,
                leadMinutes: leadMinutes,
                platformBridge: platformBridge,
                now: now
            )
        }
    }

    public func shiftWeek(
        by delta: Int,
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        guard let nextDate = calendar.date(byAdding: .day, value: delta * 7, to: selectedDate) else {
            return
        }
        isUsingExplicitSemester = false
        selectedDate = calendar.startOfDay(for: nextDate)
        displayedMonth = Self.startOfMonth(for: selectedDate, calendar: calendar)
        await reloadSchedule(
            repository: repository,
            language: language,
            bellSchedule: bellSchedule,
            remindersEnabled: remindersEnabled,
            leadMinutes: leadMinutes,
            platformBridge: platformBridge,
            now: now
        )
    }

    public func shiftMonth(
        by delta: Int,
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        guard let nextMonth = calendar.date(byAdding: .month, value: delta, to: displayedMonth) else {
            return
        }
        isUsingExplicitSemester = false
        displayedMonth = Self.startOfMonth(for: nextMonth, calendar: calendar)
        selectedDate = displayedMonth
        await reloadSchedule(
            repository: repository,
            language: language,
            bellSchedule: bellSchedule,
            remindersEnabled: remindersEnabled,
            leadMinutes: leadMinutes,
            platformBridge: platformBridge,
            now: now
        )
    }

    public func jumpToToday(
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        isUsingExplicitSemester = false
        let today = calendar.startOfDay(for: now)
        selectedDate = today
        displayedMonth = Self.startOfMonth(for: today, calendar: calendar)
        await reloadSchedule(
            repository: repository,
            language: language,
            bellSchedule: bellSchedule,
            remindersEnabled: remindersEnabled,
            leadMinutes: leadMinutes,
            platformBridge: platformBridge,
            now: now
        )
    }

    public func selectSemester(
        _ semester: SemesterInfo,
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule,
        remindersEnabled: Bool,
        leadMinutes: Int,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        selectedSemester = semester
        let expectedRevision = loadRevision &+ 1
        isUsingExplicitSemester = !semester.isActive

        await reloadSchedule(
            repository: repository,
            language: language,
            bellSchedule: bellSchedule,
            remindersEnabled: remindersEnabled,
            leadMinutes: leadMinutes,
            platformBridge: platformBridge,
            now: now
        )

        guard expectedRevision == loadRevision else { return }
        if !semester.isActive, let firstEntryDate = entries.first?.date {
            selectedDate = calendar.startOfDay(for: firstEntryDate)
            displayedMonth = Self.startOfMonth(for: selectedDate, calendar: calendar)
        } else if semester.isActive {
            let today = calendar.startOfDay(for: now)
            selectedDate = today
            displayedMonth = Self.startOfMonth(for: today, calendar: calendar)
        }
    }

    public func syncReminders(
        enabled: Bool,
        leadMinutes: Int,
        bellSchedule: PeriodClockSchedule,
        platformBridge: any PlatformBridge,
        now: Date = Date()
    ) async {
        remindersSyncError = nil
        guard enabled else {
            await platformBridge.cancelAllStudyReminders()
            scheduledRemindersCount = 0
            return
        }

        let upcoming = Self.buildUpcomingReminders(
            from: entries,
            leadMinutes: leadMinutes,
            bellSchedule: bellSchedule,
            calendar: calendar,
            now: now
        )
        do {
            try await platformBridge.syncStudyReminders(upcoming)
            scheduledRemindersCount = upcoming.count
        } catch {
            Self.logger.warning("Study reminder sync failed: \(error.localizedDescription, privacy: .public)")
            remindersSyncError = error.localizedDescription
        }
    }

    public func weekDays(containing date: Date? = nil) -> [Date] {
        let target = calendar.startOfDay(for: date ?? selectedDate)
        let weekday = calendar.component(.weekday, from: target)
        // Monday-first offset: Monday (2) -> 0 ... Sunday (1) -> 6.
        let daysSinceMonday = (weekday - 2 + 7) % 7
        guard let monday = calendar.date(byAdding: .day, value: -daysSinceMonday, to: target) else {
            return [target]
        }
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: monday)
        }
    }

    public func monthGridDays(for monthDate: Date? = nil) -> [Date?] {
        let monthStart = Self.startOfMonth(for: monthDate ?? displayedMonth, calendar: calendar)
        guard let dayRange = calendar.range(of: .day, in: .month, for: monthStart) else {
            return []
        }

        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingEmpty = (firstWeekday - 2 + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leadingEmpty)

        for day in dayRange {
            if let date = calendar.date(byAdding: .day, value: day - 1, to: monthStart) {
                cells.append(date)
            }
        }

        let remainder = cells.count % 7
        if remainder != 0 {
            cells.append(contentsOf: Array(repeating: nil, count: 7 - remainder))
        }
        return cells
    }

    struct Day {
        let entries: [ScheduleEntry]
        let hasLesson: Bool
        let hasExam: Bool
    }

    /// Index once per response. Both calendar modes look up the same local civil days.
    static func index(_ entries: [ScheduleEntry], calendar: Calendar) -> [Date: Day] {
        Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }.mapValues { group in
            let sorted = group.sorted { lhs, rhs in
                if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
                if lhs.endPeriod != rhs.endPeriod { return lhs.endPeriod < rhs.endPeriod }
                if lhs.kind.isExam != rhs.kind.isExam { return lhs.kind.isExam }
                return lhs.id < rhs.id
            }
            return Day(entries: sorted, hasLesson: group.contains { !$0.kind.isExam },
                       hasExam: group.contains { $0.kind.isExam })
        }
    }

    public func entries(on date: Date) -> [ScheduleEntry] {
        days[calendar.startOfDay(for: date)]?.entries ?? []
    }

    public func dayIndicators(for date: Date) -> (hasLesson: Bool, hasExam: Bool) {
        let day = days[calendar.startOfDay(for: date)]
        return (day?.hasLesson ?? false, day?.hasExam ?? false)
    }

    public func reset(referenceDate: Date = Date()) {
        loadRevision &+= 1
        isChangingRange = false
        let normalized = calendar.startOfDay(for: referenceDate)
        viewMode = .week
        semesters = []
        selectedSemester = nil
        selectedDate = normalized
        displayedMonth = Self.startOfMonth(for: normalized, calendar: calendar)
        entries = []
        widgetUpdate = nil
        cachedLessons = []
        cachedExams = []
        staleCachedAt = nil
        isLoading = false
        isRefreshing = false
        errorMessage = nil
        scheduledRemindersCount = 0
        remindersSyncError = nil
        isUsingExplicitSemester = false
    }

    nonisolated public static func buildUpcomingReminders(
        from entries: [ScheduleEntry],
        leadMinutes: Int,
        bellSchedule: PeriodClockSchedule,
        calendar: Calendar,
        now: Date,
        limit: Int = 48
    ) -> [LocalStudyReminder] {
        let normalizedLead = UserPreferencesSnapshot.normalizedLeadMinutes(leadMinutes)
        let leadOffset = TimeInterval(normalizedLead * 60)

        let reminders: [LocalStudyReminder] = entries.compactMap { entry in
            guard let interval = bellSchedule.resolveTimeInterval(for: entry, calendar: calendar) else {
                return nil
            }
            let triggerDate = interval.start.addingTimeInterval(-leadOffset)
            guard triggerDate > now else { return nil }

            return LocalStudyReminder(
                id: "vau-reminder-\(entry.id)-\(normalizedLead)",
                scheduleEntryID: entry.id,
                subjectName: entry.subjectName,
                roomCode: entry.displayRoomCode,
                classStartDate: interval.start,
                triggerDate: triggerDate,
                leadMinutes: normalizedLead,
                isExam: entry.kind.isExam
            )
        }
        .sorted { $0.triggerDate < $1.triggerDate }

        return Array(reminders.prefix(max(0, limit)))
    }

    private static func startOfMonth(for date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    private func capture<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async -> Result<Value, Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }
}
