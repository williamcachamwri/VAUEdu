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
    public private(set) var avatarData: Data?
    public private(set) var scheduleEntries: [ScheduleEntry] = []
    public private(set) var latestNotices: [NewsArticleSummary] = []
    public private(set) var pendingSurveysCount: Int = 0
    public private(set) var liveStatus: LiveClassStatus = .noClassesToday
    public private(set) var staleCachedAt: Date?
    public private(set) var isLoading: Bool = false
    public private(set) var isRefreshing: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var lastUpdatedAt: Date?
    private(set) var widgetUpdate: Date?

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
        async let avatarResult = capture { try await repository.fetchAvatarData() }
        async let lessonsResult = capture {
            try await repository.fetchWeeklySchedule(date: now, isMonthly: false, language: language)
        }
        async let examsResult = capture { try await repository.fetchExamSchedule() }
        async let newsResult = capture {
            try await repository.fetchNewsPage(pageNumber: 1, pageSize: 3, categoryID: nil, search: nil)
        }
        async let pendingSurveysResult = capture {
            try await repository.fetchSurveys(status: .pending)
        }

        let profileOutcome = await profileResult
        let avatarOutcome = await avatarResult
        let lessonsOutcome = await lessonsResult
        let examsOutcome = await examsResult
        let newsOutcome = await newsResult
        let pendingSurveysOutcome = await pendingSurveysResult

        var staleDates: [Date] = []
        var succeededCount = 0

        if case let .success(envelope) = profileOutcome {
            summaryProfile = envelope.value
            succeededCount += 1
            if envelope.isStale { staleDates.append(envelope.cachedAt) }
        }

        if case let .success(loadedAvatar) = avatarOutcome, let loadedAvatar, !loadedAvatar.isEmpty {
            avatarData = loadedAvatar
        } else if avatarData == nil, let embedded = Self.decodeBase64Avatar(summaryProfile?.avatarBase64) {
            avatarData = embedded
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
            if case .success = lessonsOutcome { widgetUpdate = now }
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

        if case let .success(pending) = pendingSurveysOutcome {
            pendingSurveysCount = pending.count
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
        avatarData = nil
        cachedLessons = []
        cachedExams = []
        scheduleEntries = []
        latestNotices = []
        pendingSurveysCount = 0
        liveStatus = .noClassesToday
        staleCachedAt = nil
        errorMessage = nil
        lastUpdatedAt = nil
        widgetUpdate = nil
        isLoading = false
        isRefreshing = false
    }

    private static func decodeBase64Avatar(_ raw: String?) -> Data? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let payload: String
        if let commaIndex = trimmed.firstIndex(of: ","), trimmed.lowercased().hasPrefix("data:") {
            payload = String(trimmed[trimmed.index(after: commaIndex)...])
        } else {
            payload = trimmed
        }
        return Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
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
