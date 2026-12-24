import Foundation
import Observation
import VAUCore
import VAUNetworking
import VAUStorage

@Observable
public final class LMSFeed {
    private static let overviewCacheKey = "lms.dashboard.overview.v1"

    public let endpoints: LMSEndpoints
    private let cacheStore: LocalCacheStore?
    private let preferencesStore: UserPreferencesStore?
    private let platformBridge: (any PlatformBridge)?

    public private(set) var overview: LMSDashboardOverview?
    public private(set) var widgetUpdate: Date?
    public private(set) var isLoading = false
    public private(set) var isRefreshing = false
    public private(set) var failed = false
    public private(set) var errorMessage: String?
    public private(set) var courseDetails: [Int: LMSCourseDetail] = [:]
    public private(set) var attendanceReports: [Int: LMSAttendanceReport] = [:]
    public private(set) var reminderConfigs: [String: LMSDeadlineReminderConfig] = [:]

    /// Optional deep-link jump state set by Home utilities before opening `LMSHubView`.
    public var requestedHubTab: LMSHubTab?
    public var requestedTaskFilterRaw: String?

    private var inFlightOverviewTask: Task<LMSDashboardOverview?, Error>?
    private var hasHydratedReminders = false

    public init(
        endpoints: LMSEndpoints,
        cacheStore: LocalCacheStore? = nil,
        preferencesStore: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil
    ) {
        self.endpoints = endpoints
        self.cacheStore = cacheStore
        self.preferencesStore = preferencesStore
        self.platformBridge = platformBridge
    }

    public var progressSummary: LMSProgressSummary? {
        overview?.makeProgressSummary()
    }

    public var userID: Int {
        overview?.siteInfo.userID ?? 0
    }

    public func reminderConfig(for deadlineID: String) -> LMSDeadlineReminderConfig {
        reminderConfigs[deadlineID] ?? LMSDeadlineReminderConfig()
    }

    public func hydrateRemindersIfNeeded() async {
        guard !hasHydratedReminders, let preferencesStore else { return }
        hasHydratedReminders = true
        reminderConfigs = await preferencesStore.loadLMSDeadlineReminders()
    }

    public func updateReminderConfig(_ config: LMSDeadlineReminderConfig?, for deadlineID: String) async {
        if let config, !config.isEmpty {
            reminderConfigs[deadlineID] = config
        } else {
            reminderConfigs.removeValue(forKey: deadlineID)
        }
        await preferencesStore?.saveLMSDeadlineReminderConfig(config, for: deadlineID)
        await syncDeadlineNotifications()
    }

    public func syncDeadlineNotifications(now: Date = Date()) async {
        await hydrateRemindersIfNeeded()
        guard let platformBridge else { return }
        let snapshot: UserPreferencesSnapshot
        if let preferencesStore {
            snapshot = await preferencesStore.loadSnapshot()
        } else {
            snapshot = UserPreferencesSnapshot()
        }

        let deadlines = overview?.allDeadlines(now: now) ?? []
        let dueReminders = LocalLMSDeadlineReminder.buildGlobalReminders(
            deadlines: deadlines,
            enabled: snapshot.lmsDeadlineRemindersEnabled,
            leadMinutesList: snapshot.lmsDeadlineLeadMinutes,
            now: now
        )
        let openReminders = overview?.buildOpenTimeReminders(
            enabled: snapshot.lmsDeadlineRemindersEnabled,
            now: now
        ) ?? []
        let combined = (dueReminders + openReminders).sorted { $0.triggerDate < $1.triggerDate }
        try? await platformBridge.syncLMSDeadlineReminders(combined)
    }

    private func notifyNewlyPostedActivitiesIfNeeded(for fresh: LMSDashboardOverview, now: Date = Date()) async {
        let uid = fresh.siteInfo.userID
        guard uid > 0, let preferencesStore else { return }
        let snapshot = await preferencesStore.loadSnapshot()
        let previousKnown = await preferencesStore.loadKnownLMSActivityIDs(forUserID: uid)
        let (alerts, updatedKnown) = fresh.detectNewActivityAlerts(
            previousKnownIDs: previousKnown,
            enabled: snapshot.lmsDeadlineRemindersEnabled,
            now: now
        )
        await preferencesStore.saveKnownLMSActivityIDs(updatedKnown, forUserID: uid)
        if !alerts.isEmpty, let platformBridge {
            try? await platformBridge.postImmediateLMSNotifications(alerts)
        }
    }

    @discardableResult
    public func load(force: Bool = false) async -> LMSDashboardOverview? {
        await hydrateRemindersIfNeeded()
        if let existing = inFlightOverviewTask {
            return try? await existing.value
        }

        if overview == nil, let cacheStore {
            if let cached = await cacheStore.load(LMSDashboardOverview.self, forKey: Self.overviewCacheKey) {
                overview = cached.value
                widgetUpdate = Date()
            }
        }

        if !force, let overview, Date().timeIntervalSince(overview.fetchedAt) < 180 {
            await syncDeadlineNotifications()
            return overview
        }

        if overview == nil {
            isLoading = true
        } else {
            isRefreshing = true
        }

        let endpoints = self.endpoints
        let cacheStore = self.cacheStore
        let task = Task<LMSDashboardOverview?, Error> {
            let fresh = try await endpoints.fetchDashboardOverview()
            if let cacheStore {
                try? await cacheStore.save(fresh, forKey: Self.overviewCacheKey, at: fresh.fetchedAt)
            }
            return fresh
        }
        inFlightOverviewTask = task
        defer {
            inFlightOverviewTask = nil
            isLoading = false
            isRefreshing = false
        }

        do {
            if let fresh = try await task.value {
                overview = fresh
                widgetUpdate = Date()
                failed = false
                errorMessage = nil
                await notifyNewlyPostedActivitiesIfNeeded(for: fresh)
                await syncDeadlineNotifications()
                return fresh
            }
        } catch {
            failed = true
            errorMessage = error.localizedDescription
        }
        return overview
    }

    public func courseMatching(identifier: String) -> LMSCourse? {
        overview?.courses.first(where: { $0.matches(identifier: identifier) })
    }

    public func loadCourseDetail(for course: LMSCourse, force: Bool = false) async throws -> LMSCourseDetail {
        if !force, let cached = courseDetails[course.id] {
            return cached
        }
        var uid = userID
        if uid == 0 {
            let info = try await endpoints.fetchSiteInfo()
            uid = info.userID
        }
        let detail = try await endpoints.fetchCourseDetail(course: course, userID: uid)
        courseDetails[course.id] = detail
        return detail
    }

    public func toggleFavourite(course: LMSCourse) async throws {
        let next = !course.isFavourite
        try await endpoints.setCourseFavourite(courseID: course.id, favourite: next)
        if let current = overview {
            let updatedCourses = current.courses.map { item in
                item.id == course.id ? item.withFavourite(next) : item
            }
            overview = LMSDashboardOverview(
                siteInfo: current.siteInfo,
                courses: updatedCourses,
                assignments: current.assignments,
                quizzes: current.quizzes,
                forums: current.forums,
                upcomingEvents: current.upcomingEvents,
                courseGrades: current.courseGrades,
                recentItems: current.recentItems,
                notifications: current.notifications,
                unreadNotificationsCount: current.unreadNotificationsCount,
                conversations: current.conversations,
                unreadMessagesCount: current.unreadMessagesCount,
                fetchedAt: current.fetchedAt
            )
        }
        if let detail = courseDetails[course.id] {
            courseDetails[course.id] = LMSCourseDetail(
                course: detail.course.withFavourite(next),
                sections: detail.sections,
                assignments: detail.assignments,
                quizzes: detail.quizzes,
                forums: detail.forums,
                pages: detail.pages,
                gradeItems: detail.gradeItems,
                teachers: detail.teachers,
                participantCount: detail.participantCount
            )
        }
    }

    public func toggleCompletion(course: LMSCourse, cmid: Int, completed: Bool) async throws -> LMSCourseDetail {
        try await endpoints.toggleActivityCompletion(cmid: cmid, completed: completed)
        return try await loadCourseDetail(for: course, force: true)
    }

    public func saveAndOptionallySubmitAssignment(
        course: LMSCourse?,
        assignID: Int,
        onlineText: String?,
        files: [(data: Data, fileName: String, mimeType: String)],
        submitForGrading: Bool
    ) async throws {
        var draftItemID: Int?
        for file in files {
            let returnedID = try await endpoints.uploadDraftFile(
                data: file.data,
                fileName: file.fileName,
                mimeType: file.mimeType,
                itemID: draftItemID ?? 0
            )
            draftItemID = returnedID
        }
        try await endpoints.saveAssignmentSubmission(
            assignID: assignID,
            onlineText: onlineText,
            draftItemID: draftItemID
        )
        if submitForGrading {
            try await endpoints.submitAssignmentForGrading(assignID: assignID)
        }
        if let course {
            _ = try? await loadCourseDetail(for: course, force: true)
        }
        _ = await load(force: true)
    }

    public func loadAttendance(cmid: Int, force: Bool = false) async throws -> LMSAttendanceReport {
        if !force, let cached = attendanceReports[cmid] {
            return cached
        }
        let report = try await endpoints.fetchAttendanceReport(cmid: cmid)
        attendanceReports[cmid] = report
        return report
    }

    public func downloadFile(_ file: LMSFileItem) async throws -> URL {
        try await endpoints.downloadFile(from: file)
    }

    public func loadForumDiscussions(forumID: Int) async throws -> [LMSForumDiscussion] {
        try await endpoints.fetchForumDiscussions(forumID: forumID)
    }

    public func loadDiscussionPosts(discussionID: Int) async throws -> [LMSForumPost] {
        try await endpoints.fetchDiscussionPosts(discussionID: discussionID)
    }

    public func createDiscussion(forumID: Int, subject: String, message: String) async throws {
        try await endpoints.addForumDiscussion(forumID: forumID, subject: subject, message: message)
    }

    public func replyForumPost(postID: Int, subject: String, message: String) async throws {
        try await endpoints.replyForumPost(postID: postID, subject: subject, message: message)
    }

    public func loadConversationMessages(conversationID: Int) async throws -> [LMSMessageItem] {
        var uid = userID
        if uid == 0 {
            uid = try await endpoints.fetchSiteInfo().userID
        }
        return try await endpoints.fetchConversationMessages(conversationID: conversationID, userID: uid)
    }

    public func sendMessage(conversationID: Int, text: String) async throws -> LMSMessageItem? {
        let sent = try await endpoints.sendConversationMessage(conversationID: conversationID, text: text)
        _ = await load(force: true)
        return sent
    }

    public func markConversationRead(conversationID: Int) async {
        guard userID > 0 else { return }
        try? await endpoints.markConversationRead(conversationID: conversationID, userID: userID)
    }

    public func markNotificationRead(notificationID: Int) async {
        try? await endpoints.markNotificationRead(notificationID: notificationID)
    }

    public func loadQuizDetail(_ quiz: LMSQuiz) async throws -> LMSQuiz {
        var uid = userID
        if uid == 0 {
            uid = try await endpoints.fetchSiteInfo().userID
        }
        return try await endpoints.fetchQuizDetail(quiz: quiz, userID: uid)
    }
}
