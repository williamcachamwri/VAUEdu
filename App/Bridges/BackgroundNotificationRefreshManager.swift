import BackgroundTasks
import Foundation
import os
import VAUCore
import VAUFeatures
import VAUNetworking
import VAUStorage
import WidgetKit

/// Coordinates iOS `BGAppRefreshTask` background wakeups to refresh:
/// 1. Class & exam schedule reminders + WidgetKit boarding pass
/// 2. VAU LMS newly posted assignments/quizzes, open-time alerts, deadline reminders & Widget LMS snapshot
/// 3. Cổng thi VAU upcoming exams & newly opened exam registration slot windows
nonisolated final class BackgroundNotificationRefreshManager: @unchecked Sendable {
    static let shared = BackgroundNotificationRefreshManager()
    static let taskIdentifier = "com.vinhkhang.vau.edu.refresh"

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "BackgroundRefresh"
    )
    private static let lmsOverviewCacheKey = "lms.dashboard.overview.v1"

    struct Dependencies: Sendable {
        let environment: AppEnvironment
        let sessionVault: SessionVault
        let preferencesStore: UserPreferencesStore
        let cacheStore: LocalCacheStore
        let platformBridge: any PlatformBridge
    }

    private struct State {
        var isRegistered = false
        var dependencies: Dependencies?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    private init() {}

    func register(dependencies: Dependencies) {
        let shouldRegister = state.withLock { current -> Bool in
            current.dependencies = dependencies
            guard !current.isRegistered else { return false }
            current.isRegistered = true
            return true
        }
        guard shouldRegister else { return }

        let registered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.taskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleRefresh(task: refreshTask)
        }
        Self.logger.info("BGAppRefreshTask registration=\(registered, privacy: .public)")
    }

    func scheduleNextRefresh(earliestAfterSeconds: TimeInterval = 45 * 60) {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: max(15 * 60, earliestAfterSeconds))
        do {
            try BGTaskScheduler.shared.submit(request)
            Self.logger.debug("Scheduled next BGAppRefreshTask")
        } catch {
            // Expected on iOS Simulator or when Background App Refresh is turned off by user.
            Self.logger.debug("BGAppRefreshTask submit skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    private struct SendableRefreshTaskBox: @unchecked Sendable {
        let task: BGAppRefreshTask
    }

    private func handleRefresh(task: BGAppRefreshTask) {
        scheduleNextRefresh()
        guard let deps = state.withLock({ $0.dependencies }) else {
            task.setTaskCompleted(success: false)
            return
        }

        let box = SendableRefreshTaskBox(task: task)
        let worker = Task { [weak self] in
            let ok = await self?.performBackgroundSync(using: deps) ?? false
            box.task.setTaskCompleted(success: ok)
        }

        task.expirationHandler = {
            Self.logger.notice("BGAppRefreshTask expired before finishing; cancelling worker")
            worker.cancel()
        }
    }

    func performBackgroundSync(using deps: Dependencies) async -> Bool {
        guard (try? deps.sessionVault.loadTokens()) != nil else {
            return true
        }

        let now = Date()
        let snapshot = await deps.preferencesStore.loadSnapshot()
        let httpClient = HTTPClient()
        let oidcEndpoints = OIDCEndpoints(environment: deps.environment, client: httpClient)
        let refreshCoordinator = TokenRefreshCoordinator(
            sessionVault: deps.sessionVault,
            refreshHandler: { refreshToken in
                try await oidcEndpoints.refreshAccessToken(refreshToken: refreshToken)
            }
        )
        let authedClient = AuthenticatedHTTPClient(
            client: httpClient,
            refreshCoordinator: refreshCoordinator
        )

        async let scheduleResult = refreshScheduleAndStudyReminders(
            deps: deps,
            authedClient: authedClient,
            snapshot: snapshot,
            now: now
        )
        async let lmsResult = refreshLMSNotificationsAndSnapshot(
            deps: deps,
            httpClient: httpClient,
            snapshot: snapshot,
            now: now
        )
        async let examResult = refreshExamPortalNotifications(
            deps: deps,
            httpClient: httpClient,
            snapshot: snapshot,
            now: now
        )

        let (scheduleEntries, lmsSnapshot, examSucceeded) = await (scheduleResult, lmsResult, examResult)
        let anySuccess = (scheduleEntries != nil) || (lmsSnapshot != nil) || examSucceeded

        if scheduleEntries != nil || lmsSnapshot != nil {
            let existing = WidgetAgendaStore.shared.load()
            let updatedAgenda: WidgetAgenda?
            if let scheduleEntries {
                updatedAgenda = WidgetAgenda(
                    entries: scheduleEntries,
                    bells: snapshot.fallbackBellSchedule,
                    language: snapshot.language,
                    date: now,
                    lms: lmsSnapshot ?? existing?.lms
                )
            } else if let existing, let lmsSnapshot {
                // Keep existing classes while updating LMS snapshot cleanly.
                let rebuilt = WidgetAgenda(
                    entries: [],
                    bells: snapshot.fallbackBellSchedule,
                    language: existing.language,
                    date: now,
                    lms: lmsSnapshot
                )
                updatedAgenda = existing.classes.isEmpty ? rebuilt : mergeExistingClasses(existing, with: lmsSnapshot)
            } else if let lmsSnapshot {
                updatedAgenda = WidgetAgenda(
                    entries: [],
                    bells: snapshot.fallbackBellSchedule,
                    language: snapshot.language,
                    date: now,
                    lms: lmsSnapshot
                )
            } else {
                updatedAgenda = nil
            }

            if let updatedAgenda {
                _ = await WidgetAgendaStore.shared.replace(with: updatedAgenda)
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetAgenda.kind)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }

        Self.logger.info(
            "Background sync done: schedule=\(scheduleEntries != nil, privacy: .public) lms=\(lmsSnapshot != nil, privacy: .public) exam=\(examSucceeded, privacy: .public)"
        )
        return anySuccess
    }

    private func refreshScheduleAndStudyReminders(
        deps: Dependencies,
        authedClient: AuthenticatedHTTPClient,
        snapshot: UserPreferencesSnapshot,
        now: Date
    ) async -> [ScheduleEntry]? {
        let scheduleEndpoints = ScheduleEndpoints(environment: deps.environment, client: authedClient)
        let nextWeekDate = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now

        async let thisWeekTask: [ScheduleEntry]? = try? await scheduleEndpoints.fetchWeeklySchedule(
            date: now,
            isMonthly: false,
            language: snapshot.language
        )
        async let nextWeekTask: [ScheduleEntry]? = try? await scheduleEndpoints.fetchWeeklySchedule(
            date: nextWeekDate,
            isMonthly: false,
            language: snapshot.language
        )
        async let examsTask: [ScheduleEntry]? = try? await scheduleEndpoints.fetchExamSchedule()

        let (thisWeek, nextWeek, exams) = await (thisWeekTask, nextWeekTask, examsTask)
        guard thisWeek != nil || nextWeek != nil || exams != nil else { return nil }

        let lessons = (thisWeek ?? []) + (nextWeek ?? [])
        let merged = ScheduleEndpoints.mergeSchedule(lessons: lessons, exams: exams ?? [])

        if snapshot.studyRemindersEnabled {
            var academicCalendar = Calendar(identifier: .gregorian)
            academicCalendar.firstWeekday = 2
            academicCalendar.timeZone = .current
            let reminders = ScheduleStore.buildUpcomingReminders(
                from: merged,
                leadMinutes: snapshot.reminderLeadMinutes,
                bellSchedule: snapshot.fallbackBellSchedule,
                calendar: academicCalendar,
                now: now
            )
            try? await deps.platformBridge.syncStudyReminders(reminders)
        }
        return merged
    }

    private func refreshLMSNotificationsAndSnapshot(
        deps: Dependencies,
        httpClient: HTTPClient,
        snapshot: UserPreferencesSnapshot,
        now: Date
    ) async -> WidgetAgenda.LMSSnapshot? {
        let bridge = deps.platformBridge
        let lmsEndpoints = LMSEndpoints(
            environment: deps.environment,
            client: httpClient,
            credentialProvider: { force in
                try await bridge.acquirePortalCookieHeader(for: .lms, forceRefresh: force)
            }
        )
        guard let overview = try? await lmsEndpoints.fetchDashboardOverview() else { return nil }
        try? await deps.cacheStore.save(overview, forKey: Self.lmsOverviewCacheKey, at: overview.fetchedAt)

        if overview.siteInfo.userID > 0 {
            let previousKnown = await deps.preferencesStore.loadKnownLMSActivityIDs(forUserID: overview.siteInfo.userID)
            let (alerts, updatedKnown) = overview.detectNewActivityAlerts(
                previousKnownIDs: previousKnown,
                enabled: snapshot.lmsDeadlineRemindersEnabled,
                now: now
            )
            await deps.preferencesStore.saveKnownLMSActivityIDs(updatedKnown, forUserID: overview.siteInfo.userID)
            if !alerts.isEmpty {
                try? await bridge.postImmediateLMSNotifications(alerts)
            }
        }

        let deadlines = overview.allDeadlines(now: now)
        let dueReminders = LocalLMSDeadlineReminder.buildGlobalReminders(
            deadlines: deadlines,
            enabled: snapshot.lmsDeadlineRemindersEnabled,
            leadMinutesList: snapshot.lmsDeadlineLeadMinutes,
            now: now
        )
        let openReminders = overview.buildOpenTimeReminders(
            enabled: snapshot.lmsDeadlineRemindersEnabled,
            now: now
        )
        let combined = (dueReminders + openReminders).sorted { $0.triggerDate < $1.triggerDate }
        try? await bridge.syncLMSDeadlineReminders(combined)

        return WidgetAgenda.LMSSnapshot(from: overview, now: now)
    }

    private func refreshExamPortalNotifications(
        deps: Dependencies,
        httpClient: HTTPClient,
        snapshot: UserPreferencesSnapshot,
        now: Date
    ) async -> Bool {
        let enabled = snapshot.studyRemindersEnabled || snapshot.lmsDeadlineRemindersEnabled
        guard enabled else { return true }

        let bridge = deps.platformBridge
        let portalEndpoints = NativePortalEndpoints(
            environment: deps.environment,
            client: httpClient,
            cookieProvider: { scope, force in
                try await bridge.acquirePortalCookieHeader(for: scope, forceRefresh: force)
            }
        )
        guard let overview = try? await portalEndpoints.fetchExamPortalOverview() else { return false }

        let scheduled = overview.buildUpcomingExamAndRegistrationReminders(
            enabled: enabled,
            leadMinutes: snapshot.reminderLeadMinutes,
            now: now
        )
        try? await bridge.syncExamPortalReminders(scheduled)

        let accountKey = (try? deps.sessionVault.loadExternalWebCredentials())?.username
            ?? deps.sessionVault.loadRememberedUsername()
            ?? ""
        if !accountKey.isEmpty {
            let previous = await deps.preferencesStore.loadKnownExamOpenPeriodIDs(forAccount: accountKey)
            let (openAlerts, updated) = overview.detectNewOpenExamRegistrationAlerts(
                previousKnownIDs: previous,
                enabled: enabled,
                now: now
            )
            await deps.preferencesStore.saveKnownExamOpenPeriodIDs(updated, forAccount: accountKey)

            let previousStatuses = await deps.preferencesStore.loadKnownExamStatuses(forAccount: accountKey)
            let (statusAlerts, updatedStatuses) = overview.detectExamStatusChangeAlerts(
                previousStatuses: previousStatuses,
                enabled: enabled,
                now: now
            )
            await deps.preferencesStore.saveKnownExamStatuses(updatedStatuses, forAccount: accountKey)

            let combinedAlerts = openAlerts + statusAlerts
            if !combinedAlerts.isEmpty {
                try? await bridge.postImmediateExamPortalNotifications(combinedAlerts)
            }
        }
        return true
    }

    private func mergeExistingClasses(_ existing: WidgetAgenda, with lms: WidgetAgenda.LMSSnapshot) -> WidgetAgenda {
        // Re-encode existing classes + new LMS snapshot cleanly via JSON round-trip.
        struct WireAgenda: Encodable {
            let language: AppLanguage
            let expiresAt: Date
            let classes: [WidgetAgenda.Class]
            let lms: WidgetAgenda.LMSSnapshot
        }
        let wire = WireAgenda(
            language: existing.language,
            expiresAt: existing.expiresAt,
            classes: existing.classes,
            lms: lms
        )
        if let data = try? JSONEncoder().encode(wire),
           let decoded = try? JSONDecoder().decode(WidgetAgenda.self, from: data)
        {
            return decoded
        }
        return existing
    }
}
