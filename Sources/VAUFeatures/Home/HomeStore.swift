import Foundation
import Observation
import os
import VAUCore
import VAUNetworking

@Observable
public final class HomeStore {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "HomeStore"
    )

    public private(set) var summaryProfile: StudentSummaryProfile?
    public private(set) var scheduleEntries: [ScheduleEntry] = []
    public private(set) var latestNotices: [NewsArticleSummary] = []
    public private(set) var liveStatus: LiveClassStatus = .noClassesToday
    public private(set) var staleCachedAt: Date?
    public private(set) var isLoading: Bool = false
    public private(set) var isRefreshing: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var lastUpdatedAt: Date?

    private let calendar: Calendar
    private var cachedLessons: [ScheduleEntry] = []
    private var cachedExams: [ScheduleEntry] = []

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func load(
        repository: any StudentDataRepository,
        language: AppLanguage,
        bellSchedule: PeriodClockSchedule = .defaultVAU,
        now: Date = Date(),
        isRefresh: Bool = false
    ) async {
        if isRefresh {
            isRefreshing = true
        } else if summaryProfile == nil && scheduleEntries.isEmpty && latestNotices.isEmpty {
            isLoading = true
        }
        defer {
            isLoading = false
            isRefreshing = false
        }

        async let profileResult = capture { try await repository.fetchSummaryProfile() }
        async let lessonsResult = capture {
            try await repository.fetchWeeklySchedule(date: now, isMonthly: false, language: language)
        }
        async let examsResult = capture { try await repository.fetchExamSchedule() }
        async let newsResult = capture {
            try await repository.fetchNewsPage(pageNumber: 1, pageSize: 3, categoryID: nil, search: nil)
        }

        let profileOutcome = await profileResult
        let lessonsOutcome = await lessonsResult
        let examsOutcome = await examsResult
        let newsOutcome = await newsResult

        var staleDates: [Date] = []
        var succeededCount = 0

        if case let .success(envelope) = profileOutcome {
            summaryProfile = envelope.value
            succeededCount += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        var scheduleLoaded = false

        if case let .success(envelope) = lessonsOutcome {
            cachedLessons = envelope.value
            scheduleLoaded = true
            succeededCount += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if case let .success(envelope) = examsOutcome {
            cachedExams = envelope.value
            scheduleLoaded = true
            succeededCount += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if scheduleLoaded {
            let merged = ScheduleEndpoints.mergeSchedule(lessons: cachedLessons, exams: cachedExams)
            scheduleEntries = merged
            liveStatus = LiveClassStatus.evaluate(
                entries: merged,
                at: now,
                schedule: bellSchedule,
                calendar: calendar
            )
        }

        if case let .success(envelope) = newsOutcome {
            latestNotices = Array(envelope.value.items.prefix(3))
            succeededCount += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if succeededCount == 0 {
            Self.logger.error("All Home data fetches failed")
            if summaryProfile == nil && scheduleEntries.isEmpty && latestNotices.isEmpty {
                errorMessage = L10n.string("errors.load_failed", language: language)
            }
        } else {
            errorMessage = nil
            staleCachedAt = staleDates.min()
            lastUpdatedAt = now
        }
    }

    public func recomputeLiveStatus(
        at now: Date = Date(),
        bellSchedule: PeriodClockSchedule = .defaultVAU
    ) {
        liveStatus = LiveClassStatus.evaluate(
            entries: scheduleEntries,
            at: now,
            schedule: bellSchedule,
            calendar: calendar
        )
    }

    public func todayEntries(at now: Date = Date()) -> [ScheduleEntry] {
        scheduleEntries.filter { calendar.isDate($0.date, inSameDayAs: now) }
    }

    public func reset() {
        summaryProfile = nil
        cachedLessons = []
        cachedExams = []
        scheduleEntries = []
        latestNotices = []
        liveStatus = .noClassesToday
        staleCachedAt = nil
        errorMessage = nil
        lastUpdatedAt = nil
        isLoading = false
        isRefreshing = false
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
