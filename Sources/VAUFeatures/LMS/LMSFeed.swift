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

    public private(set) var overview: LMSDashboardOverview?
    public private(set) var isLoading = false
    public private(set) var isRefreshing = false
    public private(set) var failed = false
    public private(set) var errorMessage: String?
    public private(set) var courseDetails: [Int: LMSCourseDetail] = [:]
    public private(set) var attendanceReports: [Int: LMSAttendanceReport] = [:]

    private var inFlightOverviewTask: Task<LMSDashboardOverview?, Error>?

    public init(
        endpoints: LMSEndpoints,
        cacheStore: LocalCacheStore? = nil
    ) {
        self.endpoints = endpoints
        self.cacheStore = cacheStore
    }

    public var progressSummary: LMSProgressSummary? {
        overview?.makeProgressSummary()
    }

    public var userID: Int {
        overview?.siteInfo.userID ?? 0
    }

    @discardableResult
    public func load(force: Bool = false) async -> LMSDashboardOverview? {
        if let existing = inFlightOverviewTask {
            return try? await existing.value
        }

        if overview == nil, let cacheStore {
            if let cached = await cacheStore.load(LMSDashboardOverview.self, forKey: Self.overviewCacheKey) {
                overview = cached.value
            }
        }

        if !force, let overview, Date().timeIntervalSince(overview.fetchedAt) < 180 {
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
                failed = false
                errorMessage = nil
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
