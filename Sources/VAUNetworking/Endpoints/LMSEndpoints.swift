import CryptoKit
import Foundation
import VAUCore

public enum LMSError: Error, LocalizedError, Equatable, Sendable {
    case invalidCredentials(String)
    case moodleException(code: String, message: String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidCredentials(msg): msg
        case let .moodleException(_, message): message
        case let .invalidResponse(msg): msg
        }
    }
}

public struct LMSEndpoints: Sendable {
    public let environment: AppEnvironment
    public let client: HTTPClient
    public let credentialProvider: @Sendable (_ forceRefresh: Bool) async throws -> String?

    private static let formUnreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        credentialProvider: @escaping @Sendable (_ forceRefresh: Bool) async throws -> String?
    ) {
        self.environment = environment
        self.client = client
        self.credentialProvider = credentialProvider
    }

    // MARK: - Core Moodle REST Transport

    private func acquireCredentials(forceRefresh: Bool) async throws -> LMSSessionCredentials {
        guard let raw = try await credentialProvider(forceRefresh),
              let creds = LMSSessionCredentials.decode(from: raw)
        else {
            throw AuthError.sessionExpired("Vui lòng đăng nhập lại để kết nối VAU LMS.")
        }
        return creds
    }

    private func callWS(
        function: String,
        params: [(String, String)] = []
    ) async throws -> Any {
        var forceRefresh = false
        for attempt in 0..<2 {
            let creds = try await acquireCredentials(forceRefresh: forceRefresh)
            var formPairs: [(String, String)] = [
                ("wstoken", creds.wsToken),
                ("wsfunction", function),
                ("moodlewsrestformat", "json"),
            ]
            formPairs.append(contentsOf: params)

            let body = Self.formEncoded(formPairs)
            let request = try HTTPRequest.make(
                baseURL: environment.lmsBaseURL,
                path: "/webservice/rest/server.php",
                method: .post,
                headers: [
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Accept": "application/json",
                ],
                body: body
            )

            let response: HTTPResponse
            do {
                response = try await client.execute(request)
            } catch let HTTPError.httpStatus(code, _, _) where (code == 401 || code == 403) && attempt == 0 {
                forceRefresh = true
                continue
            }

            let jsonObject: Any
            do {
                jsonObject = try JSONSerialization.jsonObject(with: response.body, options: [.fragmentsAllowed])
            } catch {
                throw LMSError.invalidResponse("Phản hồi từ VAU LMS không đúng định dạng JSON.")
            }

            if let dict = jsonObject as? [String: Any],
               let exception = dict["exception"] as? String,
               !exception.isEmpty
            {
                let code = (dict["errorcode"] as? String) ?? exception
                let message = (dict["message"] as? String) ?? "Lỗi hệ thống VAU LMS (\(code))."
                if Self.isTokenExpiryCode(code) && attempt == 0 {
                    forceRefresh = true
                    continue
                }
                throw LMSError.moodleException(code: code, message: message)
            }
            return jsonObject
        }
        throw AuthError.sessionExpired("Phiên VAU LMS đã hết hạn. Vui lòng thử lại.")
    }

    private static func isTokenExpiryCode(_ code: String) -> Bool {
        let lower = code.lowercased()
        return lower == "invalidtoken"
            || lower == "accessexception"
            || lower == "requireloginerror"
            || lower == "invalidlogin"
    }

    // MARK: - Dashboard Overview & Home Progress

    public func fetchSiteInfo() async throws -> LMSSiteInfo {
        let raw = try await callWS(function: "core_webservice_get_site_info")
        guard let dict = raw as? [String: Any] else {
            throw LMSError.invalidResponse("Không đọc được thông tin tài khoản VAU LMS.")
        }
        return parseSiteInfo(from: dict)
    }

    public func fetchDashboardOverview() async throws -> LMSDashboardOverview {
        let siteInfo = try await fetchSiteInfo()
        let userID = siteInfo.userID

        async let timelineCoursesTask = fetchEnrolledCourses(userID: userID)
        async let gradesTask = fetchCourseGradesBestEffort(userID: userID)
        async let upcomingTask = fetchUpcomingEventsBestEffort()
        async let actionEventsTask = fetchActionEventsBestEffort()
        async let recentTask = fetchRecentItemsBestEffort()
        async let notificationsTask = fetchNotificationsBestEffort(userID: userID)
        async let conversationsTask = fetchConversationsBestEffort(userID: userID)

        let (
            baseCourses,
            courseGrades,
            upcomingEvents,
            actionEvents,
            recentItems,
            notifTuple,
            convTuple
        ) = try await (
            timelineCoursesTask,
            gradesTask,
            upcomingTask,
            actionEventsTask,
            recentTask,
            notificationsTask,
            conversationsTask
        )

        let courseIDs = baseCourses.map(\.id)
        let courseNameByID = Dictionary(uniqueKeysWithValues: baseCourses.map { ($0.id, $0.cleanTitle) })

        async let assignmentsTask = fetchAssignmentsWithStatus(
            courseIDs: courseIDs,
            courseNameByID: courseNameByID
        )
        async let quizzesTask = fetchQuizzesWithAttempts(
            courseIDs: courseIDs,
            userID: userID,
            courseNameByID: courseNameByID
        )
        async let forumsTask = fetchForumsForCoursesBestEffort(courseIDs: courseIDs)

        let (assignments, quizzes, forums) = await (assignmentsTask, quizzesTask, forumsTask)

        let gradeByCourse = Dictionary(
            uniqueKeysWithValues: courseGrades.compactMap { g -> (Int, String)? in
                let trimmed = g.gradeFormatted.trimmingCharacters(in: .whitespacesAndNewlines)
                return (trimmed.isEmpty || trimmed == "-") ? nil : (g.courseID, trimmed)
            }
        )

        let enrichedCourses: [LMSCourse] = baseCourses.map { course in
            let courseAssigns = assignments.filter { $0.courseID == course.id }
            let courseQuizzes = quizzes.filter { $0.courseID == course.id }
            return course.withMetrics(
                assignmentTotal: courseAssigns.count,
                assignmentSubmitted: courseAssigns.filter(\.isSubmitted).count,
                assignmentSubmittedLate: courseAssigns.filter(\.isSubmittedLate).count,
                assignmentGraded: courseAssigns.filter(\.isGraded).count,
                quizTotal: courseQuizzes.count,
                quizFinished: courseQuizzes.filter(\.isFinished).count,
                gradeText: gradeByCourse[course.id]
            )
        }.sorted { lhs, rhs in
            if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }
            if lhs.semesterSortRank != rhs.semesterSortRank {
                return lhs.semesterSortRank > rhs.semesterSortRank
            }
            return lhs.cleanTitle.localizedStandardCompare(rhs.cleanTitle) == .orderedAscending
        }

        // Merge calendar upcoming + action events deduplicated by event id.
        var seenEvents = Set<Int>()
        var mergedEvents: [LMSCalendarEvent] = []
        for event in (upcomingEvents + actionEvents).sorted(by: { $0.startDate < $1.startDate }) {
            if seenEvents.insert(event.id).inserted {
                mergedEvents.append(event)
            }
        }

        return LMSDashboardOverview(
            siteInfo: siteInfo,
            courses: enrichedCourses,
            assignments: assignments,
            quizzes: quizzes,
            forums: forums,
            upcomingEvents: mergedEvents,
            courseGrades: courseGrades,
            recentItems: recentItems,
            notifications: notifTuple.items,
            unreadNotificationsCount: notifTuple.unread,
            conversations: convTuple.items,
            unreadMessagesCount: convTuple.unread,
            fetchedAt: Date()
        )
    }

    public func fetchEnrolledCourses(userID: Int) async throws -> [LMSCourse] {
        async let timelineRaw = try? await callWS(
            function: "core_course_get_enrolled_courses_by_timeline_classification",
            params: [("classification", "all"), ("limit", "80"), ("offset", "0")]
        )
        async let userCoursesRaw = try await callWS(
            function: "core_enrol_get_users_courses",
            params: [("userid", "\(userID)")]
        )

        let (timelineAny, userCoursesAny) = try await (timelineRaw, userCoursesRaw)
        var byID: [Int: LMSCourse] = [:]

        if let userList = userCoursesAny as? [[String: Any]] {
            for item in userList {
                if let course = parseCourse(from: item) {
                    byID[course.id] = course
                }
            }
        }
        if let timelineDict = timelineAny as? [String: Any],
           let coursesArr = timelineDict["courses"] as? [[String: Any]]
        {
            for item in coursesArr {
                if let course = parseCourse(from: item, merging: byID[JSONExtract.int(item, keys: ["id"]) ?? -1]) {
                    byID[course.id] = course
                }
            }
        }
        return Array(byID.values)
    }

    // MARK: - Course Detail

    public func fetchCourseDetail(
        course: LMSCourse,
        userID: Int
    ) async throws -> LMSCourseDetail {
        let cid = "\(course.id)"
        let nameMap = [course.id: course.cleanTitle]

        async let contentsTask = callWS(function: "core_course_get_contents", params: [("courseid", cid)])
        async let completionTask = try? await callWS(
            function: "core_completion_get_activities_completion_status",
            params: [("courseid", cid), ("userid", "\(userID)")]
        )
        async let assignsTask = fetchAssignmentsWithStatus(courseIDs: [course.id], courseNameByID: nameMap)
        async let quizzesTask = fetchQuizzesWithAttempts(courseIDs: [course.id], userID: userID, courseNameByID: nameMap)
        async let forumsTask = fetchForumsBestEffort(courseID: course.id)
        async let pagesTask = fetchPagesBestEffort(courseID: course.id)
        async let urlsTask = fetchURLsBestEffort(courseID: course.id)
        async let gradesTask = fetchCourseGradeItemsBestEffort(courseID: course.id, userID: userID)
        async let usersTask = fetchParticipantsBestEffort(courseID: course.id)

        let (
            contentsRaw,
            completionRaw,
            assignments,
            quizzes,
            forums,
            pages,
            urlByCMID,
            gradeItems,
            participants
        ) = try await (
            contentsTask,
            completionTask,
            assignsTask,
            quizzesTask,
            forumsTask,
            pagesTask,
            urlsTask,
            gradesTask,
            usersTask
        )

        var completionByCMID: [Int: (tracking: Int, state: Int)] = [:]
        if let compDict = completionRaw as? [String: Any],
           let statuses = compDict["statuses"] as? [[String: Any]]
        {
            for item in statuses {
                if let cmid = JSONExtract.int(item, keys: ["cmid"]) {
                    let tracking = JSONExtract.int(item, keys: ["tracking"]) ?? 0
                    let state = JSONExtract.int(item, keys: ["state"]) ?? 0
                    completionByCMID[cmid] = (tracking, state)
                }
            }
        }

        let sections: [LMSCourseSection]
        if let secList = contentsRaw as? [[String: Any]] {
            sections = secList.compactMap { parseSection(from: $0, completionByCMID: completionByCMID, urlByCMID: urlByCMID) }
        } else {
            sections = []
        }

        let updatedCourse = course.withMetrics(
            assignmentTotal: assignments.count,
            assignmentSubmitted: assignments.filter(\.isSubmitted).count,
            assignmentSubmittedLate: assignments.filter(\.isSubmittedLate).count,
            assignmentGraded: assignments.filter(\.isGraded).count,
            quizTotal: quizzes.count,
            quizFinished: quizzes.filter(\.isFinished).count,
            gradeText: gradeItems.first(where: \.isCourseTotal)?.gradeFormatted
        )

        return LMSCourseDetail(
            course: updatedCourse,
            sections: sections,
            assignments: assignments,
            quizzes: quizzes,
            forums: forums,
            pages: pages,
            gradeItems: gradeItems,
            teachers: participants.filter(\.isTeacher),
            participantCount: participants.count
        )
    }

    public func setCourseFavourite(courseID: Int, favourite: Bool) async throws {
        _ = try await callWS(
            function: "core_course_set_favourite_courses",
            params: [
                ("courses[0][id]", "\(courseID)"),
                ("courses[0][favourite]", favourite ? "1" : "0"),
            ]
        )
    }

    public func toggleActivityCompletion(cmid: Int, completed: Bool) async throws {
        _ = try await callWS(
            function: "core_completion_update_activity_completion_status_manually",
            params: [
                ("cmid", "\(cmid)"),
                ("completed", completed ? "1" : "0"),
            ]
        )
    }

    // MARK: - Assignments & Submissions

    public func fetchAssignmentStatus(assignID: Int) async throws -> AssignmentStatusPatch {
        let raw = try await callWS(
            function: "mod_assign_get_submission_status",
            params: [("assignid", "\(assignID)")]
        )
        guard let dict = raw as? [String: Any] else {
            return AssignmentStatusPatch()
        }
        return parseAssignmentStatus(from: dict)
    }

    public func uploadDraftFile(
        data: Data,
        fileName: String,
        mimeType: String,
        itemID: Int = 0
    ) async throws -> Int {
        var forceRefresh = false
        for attempt in 0..<2 {
            let creds = try await acquireCredentials(forceRefresh: forceRefresh)
            let boundary = "VAULMS-\(UUID().uuidString)"
            var body = Data()
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"file_1\"; filename=\"\(fileName)\"\r\n".utf8))
            body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
            body.append(data)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))

            let request = try HTTPRequest.make(
                baseURL: environment.lmsBaseURL,
                path: "/webservice/upload.php",
                method: .post,
                queryItems: [
                    URLQueryItem(name: "token", value: creds.wsToken),
                    URLQueryItem(name: "filearea", value: "draft"),
                    URLQueryItem(name: "itemid", value: "\(itemID)"),
                ],
                headers: [
                    "Content-Type": "multipart/form-data; boundary=\(boundary)",
                    "Accept": "application/json",
                ],
                body: body
            )

            let response = try await client.execute(request)
            let parsed = try JSONSerialization.jsonObject(with: response.body)
            if let dict = parsed as? [String: Any],
               let err = dict["error"] as? String
            {
                let code = (dict["errorcode"] as? String) ?? ""
                if Self.isTokenExpiryCode(code) && attempt == 0 {
                    forceRefresh = true
                    continue
                }
                throw LMSError.moodleException(code: code, message: err)
            }
            if let arr = parsed as? [[String: Any]],
               let first = arr.first,
               let returnedItemID = JSONExtract.int(first, keys: ["itemid"])
            {
                return returnedItemID
            }
            throw LMSError.invalidResponse("Không tải lên được tệp bài nộp lên VAU LMS.")
        }
        throw AuthError.sessionExpired("Phiên VAU LMS đã hết hạn.")
    }

    public func saveAssignmentSubmission(
        assignID: Int,
        onlineText: String?,
        draftItemID: Int?
    ) async throws {
        var params: [(String, String)] = [("assignmentid", "\(assignID)")]
        if let onlineText {
            params.append(("plugindata[onlinetext_editor][text]", onlineText))
            params.append(("plugindata[onlinetext_editor][format]", "1"))
            params.append(("plugindata[onlinetext_editor][itemid]", "0"))
        }
        if let draftItemID, draftItemID > 0 {
            params.append(("plugindata[files_filemanager]", "\(draftItemID)"))
        }
        _ = try await callWS(function: "mod_assign_save_submission", params: params)
    }

    public func submitAssignmentForGrading(assignID: Int) async throws {
        _ = try await callWS(
            function: "mod_assign_submit_for_grading",
            params: [
                ("assignmentid", "\(assignID)"),
                ("acceptsubmissionstatement", "1"),
            ]
        )
    }

    // MARK: - Quizzes

    public func fetchQuizDetail(quiz: LMSQuiz, userID: Int) async throws -> LMSQuiz {
        let qid = "\(quiz.id)"
        async let attRaw = try? await callWS(
            function: "mod_quiz_get_user_attempts",
            params: [("quizid", qid), ("userid", "\(userID)"), ("status", "all")]
        )
        async let bestRaw = try? await callWS(
            function: "mod_quiz_get_user_best_grade",
            params: [("quizid", qid), ("userid", "\(userID)")]
        )
        async let accessRaw = try? await callWS(
            function: "mod_quiz_get_quiz_access_information",
            params: [("quizid", qid)]
        )

        let (att, best, access) = await (attRaw, bestRaw, accessRaw)
        let attempts = parseQuizAttempts(from: att)
        var bestGrade: Double?
        if let bDict = best as? [String: Any],
           JSONExtract.bool(bDict, keys: ["hasgrade"]) == true
        {
            bestGrade = JSONExtract.double(bDict, keys: ["grade"])
        }
        let accessDict = access as? [String: Any]
        let canAttempt = accessDict.flatMap { JSONExtract.bool($0, keys: ["canattempt"]) } ?? false
        let reasons = (accessDict?["preventaccessreasons"] as? [String]) ?? []

        return LMSQuiz(
            id: quiz.id,
            cmid: quiz.cmid,
            courseID: quiz.courseID,
            courseName: quiz.courseName,
            name: quiz.name,
            introHTML: quiz.introHTML,
            timeOpen: quiz.timeOpen,
            timeClose: quiz.timeClose,
            timeLimitSeconds: quiz.timeLimitSeconds,
            maxAttempts: quiz.maxAttempts,
            maxGrade: quiz.maxGrade,
            attempts: attempts,
            bestGrade: bestGrade,
            canAttempt: canAttempt && reasons.isEmpty,
            preventReasons: reasons
        )
    }

    public func startQuizAttempt(quizID: Int) async throws -> LMSQuizAttempt {
        let raw = try await callWS(
            function: "mod_quiz_start_attempt",
            params: [("quizid", "\(quizID)")]
        )
        guard let dict = raw as? [String: Any],
              let attDict = dict["attempt"] as? [String: Any],
              let attempt = parseSingleQuizAttempt(from: attDict)
        else {
            throw LMSError.invalidResponse("Không khởi tạo được lượt làm trắc nghiệm.")
        }
        return attempt
    }

    public func fetchQuizAttemptData(attemptID: Int, page: Int = 0) async throws -> (questions: [LMSQuizQuestionSlot], nextPage: Int) {
        let raw = try await callWS(
            function: "mod_quiz_get_attempt_data",
            params: [("attemptid", "\(attemptID)"), ("page", "\(page)")]
        )
        guard let dict = raw as? [String: Any] else {
            throw LMSError.invalidResponse("Không tải được câu hỏi trắc nghiệm.")
        }
        let nextPage = JSONExtract.int(dict, keys: ["nextpage"]) ?? -1
        let questions = (dict["questions"] as? [[String: Any]] ?? []).compactMap(parseQuizQuestionSlot)
        return (questions, nextPage)
    }

    public func processQuizAttempt(
        attemptID: Int,
        answers: [(String, String)],
        finish: Bool
    ) async throws -> String {
        var params: [(String, String)] = [
            ("attemptid", "\(attemptID)"),
            ("finishattempt", finish ? "1" : "0"),
        ]
        for (idx, pair) in answers.enumerated() {
            params.append(("data[\(idx)][name]", pair.0))
            params.append(("data[\(idx)][value]", pair.1))
        }
        let raw = try await callWS(function: "mod_quiz_process_attempt", params: params)
        if let dict = raw as? [String: Any], let state = JSONExtract.string(dict, keys: ["state"]) {
            return state
        }
        return finish ? "finished" : "inprogress"
    }

    public func fetchQuizAttemptReview(attemptID: Int) async throws -> (grade: String?, questions: [LMSQuizQuestionSlot]) {
        let raw = try await callWS(
            function: "mod_quiz_get_attempt_review",
            params: [("attemptid", "\(attemptID)")]
        )
        guard let dict = raw as? [String: Any] else {
            return (nil, [])
        }
        let grade = JSONExtract.string(dict, keys: ["grade"])
        let questions = (dict["questions"] as? [[String: Any]] ?? []).compactMap(parseQuizQuestionSlot)
        return (grade, questions)
    }

    // MARK: - Forums

    public func fetchForumDiscussions(forumID: Int) async throws -> [LMSForumDiscussion] {
        let raw = try await callWS(
            function: "mod_forum_get_forum_discussions",
            params: [("forumid", "\(forumID)"), ("perpage", "30")]
        )
        guard let dict = raw as? [String: Any],
              let list = dict["discussions"] as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            let discussionID = JSONExtract.int(item, keys: ["discussion"]) ?? id
            return LMSForumDiscussion(
                id: id,
                discussionID: discussionID,
                name: JSONExtract.string(item, keys: ["name", "subject"]) ?? "Chủ đề",
                subject: JSONExtract.string(item, keys: ["subject", "name"]) ?? "Chủ đề",
                messageHTML: JSONExtract.string(item, keys: ["message"]) ?? "",
                authorName: JSONExtract.string(item, keys: ["userfullname"]) ?? "",
                createdAt: Self.unixDate(JSONExtract.int(item, keys: ["created"])),
                modifiedAt: Self.unixDate(JSONExtract.int(item, keys: ["timemodified"])),
                replyCount: JSONExtract.int(item, keys: ["numreplies"]) ?? 0,
                isPinned: JSONExtract.bool(item, keys: ["pinned"]) ?? false
            )
        }
    }

    public func fetchDiscussionPosts(discussionID: Int) async throws -> [LMSForumPost] {
        let raw = try await callWS(
            function: "mod_forum_get_discussion_posts",
            params: [("discussionid", "\(discussionID)")]
        )
        guard let dict = raw as? [String: Any],
              let list = dict["posts"] as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            let author = (item["author"] as? [String: Any]).flatMap { JSONExtract.string($0, keys: ["fullname"]) }
                ?? JSONExtract.string(item, keys: ["userfullname"]) ?? ""
            let caps = item["capabilities"] as? [String: Any]
            return LMSForumPost(
                id: id,
                parentID: JSONExtract.int(item, keys: ["parentid"]),
                subject: JSONExtract.string(item, keys: ["subject"]) ?? "",
                messageHTML: JSONExtract.string(item, keys: ["message"]) ?? "",
                authorName: author,
                createdAt: Self.unixDate(JSONExtract.int(item, keys: ["timecreated"])),
                canReply: caps.flatMap { JSONExtract.bool($0, keys: ["reply"]) } ?? false
            )
        }
    }

    public func addForumDiscussion(forumID: Int, subject: String, message: String) async throws {
        _ = try await callWS(
            function: "mod_forum_add_discussion",
            params: [
                ("forumid", "\(forumID)"),
                ("subject", subject),
                ("message", message),
            ]
        )
    }

    public func replyForumPost(postID: Int, subject: String, message: String) async throws {
        _ = try await callWS(
            function: "mod_forum_add_discussion_post",
            params: [
                ("postid", "\(postID)"),
                ("subject", subject),
                ("message", message),
            ]
        )
    }

    // MARK: - Messages & Notifications

    public func fetchConversationMessages(conversationID: Int, userID: Int) async throws -> [LMSMessageItem] {
        let raw = try await callWS(
            function: "core_message_get_conversation_messages",
            params: [
                ("currentuserid", "\(userID)"),
                ("convid", "\(conversationID)"),
                ("limitnum", "50"),
                ("limitfrom", "0"),
            ]
        )
        guard let dict = raw as? [String: Any],
              let list = dict["messages"] as? [[String: Any]]
        else { return [] }
        return list.compactMap(parseMessageItem).reversed()
    }

    public func sendConversationMessage(conversationID: Int, text: String) async throws -> LMSMessageItem? {
        let raw = try await callWS(
            function: "core_message_send_messages_to_conversation",
            params: [
                ("conversationid", "\(conversationID)"),
                ("messages[0][text]", text),
                ("messages[0][textformat]", "2"),
            ]
        )
        if let list = raw as? [[String: Any]], let first = list.first {
            return parseMessageItem(from: first)
        }
        return nil
    }

    public func markConversationRead(conversationID: Int, userID: Int) async throws {
        _ = try await callWS(
            function: "core_message_mark_all_conversation_messages_as_read",
            params: [
                ("userid", "\(userID)"),
                ("conversationid", "\(conversationID)"),
            ]
        )
    }

    public func markNotificationRead(notificationID: Int) async throws {
        _ = try await callWS(
            function: "core_message_mark_notification_read",
            params: [("notificationid", "\(notificationID)")]
        )
    }

    // MARK: - Attendance (mod_attendance plugin HTML view)

    public func fetchAttendanceReport(cmid: Int) async throws -> LMSAttendanceReport {
        var forceRefresh = false
        for attempt in 0..<2 {
            let creds = try await acquireCredentials(forceRefresh: forceRefresh)
            guard let cookie = creds.cookieHeader, !cookie.isEmpty else {
                if attempt == 0 {
                    forceRefresh = true
                    continue
                }
                return LMSAttendanceReport(cmid: cmid)
            }

            let request = try HTTPRequest.make(
                baseURL: environment.lmsBaseURL,
                path: "/mod/attendance/view.php",
                queryItems: [
                    URLQueryItem(name: "id", value: "\(cmid)"),
                    URLQueryItem(name: "view", value: "5"),
                ],
                headers: [
                    "Cookie": cookie,
                    "Accept": "text/html,application/xhtml+xml",
                ],
                followRedirects: false
            )

            let response: HTTPResponse
            do {
                response = try await client.execute(request)
            } catch HTTPError.redirectBlocked where attempt == 0 {
                // Expired MoodleSession returns 303 -> /login/index.php -> /auth/vaa_sso/sso_login.php (404).
                // Intercept the redirect immediately and refresh the SSO cookie once.
                forceRefresh = true
                continue
            } catch let HTTPError.httpStatus(code, _, _) where (code == 401 || code == 403 || code == 404) && attempt == 0 {
                forceRefresh = true
                continue
            }

            let html = String(data: response.body, encoding: .utf8) ?? ""
            if html.contains("kc-form-login") || html.contains("auth/vaa_sso") || html.contains("login/index.php") {
                if attempt == 0 {
                    forceRefresh = true
                    continue
                }
                throw AuthError.sessionExpired("Phiên điểm danh LMS đã hết hạn.")
            }
            return Self.parseAttendanceHTML(html, cmid: cmid, baseURL: environment.lmsBaseURL)
        }
        return LMSAttendanceReport(cmid: cmid)
    }

    // MARK: - Authenticated File Download (PDFKit & ShareLink)

    public func downloadFile(from file: LMSFileItem) async throws -> URL {
        let dir = Self.fileCacheDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let digest = SHA256.hash(data: Data(file.fileURL.absoluteString.utf8))
            .prefix(8)
            .map { String(format: "%02x", $0) }
            .joined()
        let safeName = file.fileName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let destination = dir.appending(path: "\(digest)-\(safeName)")

        if FileManager.default.fileExists(atPath: destination.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > 0
        {
            return destination
        }

        var forceRefresh = false
        for attempt in 0..<2 {
            let creds = try await acquireCredentials(forceRefresh: forceRefresh)
            var components = URLComponents(url: file.fileURL, resolvingAgainstBaseURL: false)
            var items = components?.queryItems ?? []
            if !items.contains(where: { $0.name == "token" }) {
                items.append(URLQueryItem(name: "token", value: creds.wsToken))
            }
            components?.queryItems = items
            let resolvedURL = components?.url ?? file.fileURL

            var headers: [String: String] = ["Accept": "*/*"]
            if let cookie = creds.cookieHeader, !cookie.isEmpty {
                headers["Cookie"] = cookie
            }
            let req = HTTPRequest(url: resolvedURL, method: .get, headers: headers)
            let response: HTTPResponse
            do {
                response = try await client.execute(req)
            } catch let HTTPError.httpStatus(code, _, _) where (code == 401 || code == 403) && attempt == 0 {
                forceRefresh = true
                continue
            }

            if response.body.first == UInt8(ascii: "{"),
               let errDict = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
               let code = errDict["errorcode"] as? String
            {
                if Self.isTokenExpiryCode(code) && attempt == 0 {
                    forceRefresh = true
                    continue
                }
                throw LMSError.moodleException(
                    code: code,
                    message: (errDict["message"] as? String) ?? "Không tải được tệp từ VAU LMS."
                )
            }

            try response.body.write(to: destination, options: .atomic)
            return destination
        }
        throw AuthError.sessionExpired("Không thể tải tệp từ VAU LMS.")
    }

    public static func fileCacheDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appending(path: "com.vinhkhang.vau.edu", directoryHint: .isDirectory)
            .appending(path: "lms-files", directoryHint: .isDirectory)
    }

    // MARK: - Private Batch Fetch Helpers

    public struct AssignmentStatusPatch: Sendable {
        public var status: LMSAssignmentSubmissionState = .notSubmitted
        public var submittedAt: Date?
        public var gradingStatus: String?
        public var gradeDisplay: String?
        public var feedbackHTML: String?
        public var submittedFiles: [LMSFileItem] = []
        public var submittedOnlineText: String?
        public var canEdit: Bool = false
        public var canSubmit: Bool = false
        public var isLocked: Bool = false
        public var submissionsEnabled: Bool = true
    }

    private func fetchAssignmentsWithStatus(
        courseIDs: [Int],
        courseNameByID: [Int: String]
    ) async -> [LMSAssignment] {
        guard !courseIDs.isEmpty else { return [] }
        let params = courseIDs.enumerated().map { ("courseids[\($0.offset)]", "\($0.element)") }
        guard let raw = try? await callWS(function: "mod_assign_get_assignments", params: params),
              let dict = raw as? [String: Any],
              let courseList = dict["courses"] as? [[String: Any]]
        else {
            return []
        }

        var baseAssignments: [LMSAssignment] = []
        for courseDict in courseList {
            let cid = JSONExtract.int(courseDict, keys: ["id"]) ?? 0
            let cname = courseNameByID[cid] ?? JSONExtract.string(courseDict, keys: ["fullname", "shortname"]) ?? ""
            for aDict in (courseDict["assignments"] as? [[String: Any]] ?? []) {
                if let parsed = parseAssignment(from: aDict, courseID: cid, courseName: cname) {
                    baseAssignments.append(parsed)
                }
            }
        }
        guard !baseAssignments.isEmpty else { return [] }

        // Bounded concurrency (max 6 concurrent requests) to avoid hammering Moodle PHP workers.
        var patchByID: [Int: AssignmentStatusPatch] = [:]
        await withTaskGroup(of: (Int, AssignmentStatusPatch?).self) { group in
            var iterator = baseAssignments.makeIterator()
            for _ in 0..<6 {
                guard let next = iterator.next() else { break }
                group.addTask { (next.id, try? await self.fetchAssignmentStatus(assignID: next.id)) }
            }
            while let (assignID, patch) = await group.next() {
                if let patch { patchByID[assignID] = patch }
                if let next = iterator.next() {
                    group.addTask { (next.id, try? await self.fetchAssignmentStatus(assignID: next.id)) }
                }
            }
        }

        return baseAssignments.map { item in
            guard let p = patchByID[item.id] else { return item }
            return LMSAssignment(
                id: item.id,
                cmid: item.cmid,
                courseID: item.courseID,
                courseName: item.courseName,
                name: item.name,
                introHTML: item.introHTML,
                dueDate: item.dueDate,
                cutoffDate: item.cutoffDate,
                allowSubmissionsFromDate: item.allowSubmissionsFromDate,
                maxGrade: item.maxGrade,
                allowFileSubmission: item.allowFileSubmission,
                allowOnlineText: item.allowOnlineText,
                maxFiles: item.maxFiles,
                submissionStatus: p.status,
                submittedAt: p.submittedAt,
                gradingStatus: p.gradingStatus,
                gradeDisplay: p.gradeDisplay,
                feedbackHTML: p.feedbackHTML,
                submittedFiles: p.submittedFiles,
                submittedOnlineText: p.submittedOnlineText,
                introAttachments: item.introAttachments,
                canEdit: p.canEdit,
                canSubmit: p.canSubmit,
                isLocked: p.isLocked,
                submissionsEnabled: p.submissionsEnabled
            )
        }
    }

    private func fetchQuizzesWithAttempts(
        courseIDs: [Int],
        userID: Int,
        courseNameByID: [Int: String]
    ) async -> [LMSQuiz] {
        guard !courseIDs.isEmpty else { return [] }
        let params = courseIDs.enumerated().map { ("courseids[\($0.offset)]", "\($0.element)") }
        guard let raw = try? await callWS(function: "mod_quiz_get_quizzes_by_courses", params: params),
              let dict = raw as? [String: Any],
              let list = dict["quizzes"] as? [[String: Any]]
        else {
            return []
        }

        let baseQuizzes: [LMSQuiz] = list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]),
                  let cid = JSONExtract.int(item, keys: ["course"])
            else { return nil }
            return LMSQuiz(
                id: id,
                cmid: JSONExtract.int(item, keys: ["coursemodule"]) ?? 0,
                courseID: cid,
                courseName: courseNameByID[cid] ?? "",
                name: JSONExtract.string(item, keys: ["name"]) ?? "Trắc nghiệm",
                introHTML: JSONExtract.string(item, keys: ["intro"]),
                timeOpen: Self.unixDate(JSONExtract.int(item, keys: ["timeopen"])),
                timeClose: Self.unixDate(JSONExtract.int(item, keys: ["timeclose"])),
                timeLimitSeconds: JSONExtract.int(item, keys: ["timelimit"]) ?? 0,
                maxAttempts: JSONExtract.int(item, keys: ["attempts"]) ?? 0,
                maxGrade: JSONExtract.double(item, keys: ["grade"]) ?? 10
            )
        }

        var enriched: [Int: LMSQuiz] = [:]
        await withTaskGroup(of: LMSQuiz.self) { group in
            for q in baseQuizzes {
                group.addTask {
                    (try? await self.fetchQuizDetail(quiz: q, userID: userID)) ?? q
                }
            }
            for await q in group {
                enriched[q.id] = q
            }
        }
        return baseQuizzes.map { enriched[$0.id] ?? $0 }
    }

    private func fetchCourseGradesBestEffort(userID: Int) async -> [LMSCourseGradeSummary] {
        guard let raw = try? await callWS(
            function: "gradereport_overview_get_course_grades",
            params: [("userid", "\(userID)")]
        ),
            let dict = raw as? [String: Any],
            let grades = dict["grades"] as? [[String: Any]]
        else { return [] }
        return grades.compactMap { item in
            guard let cid = JSONExtract.int(item, keys: ["courseid"]) else { return nil }
            return LMSCourseGradeSummary(
                courseID: cid,
                gradeFormatted: JSONExtract.string(item, keys: ["grade"]) ?? "-",
                rawGrade: JSONExtract.double(item, keys: ["rawgrade"])
            )
        }
    }

    private func fetchCourseGradeItemsBestEffort(courseID: Int, userID: Int) async -> [LMSGradeItem] {
        guard let raw = try? await callWS(
            function: "gradereport_user_get_grade_items",
            params: [("courseid", "\(courseID)"), ("userid", "\(userID)")]
        ),
            let dict = raw as? [String: Any],
            let userGrades = dict["usergrades"] as? [[String: Any]],
            let first = userGrades.first,
            let items = first["gradeitems"] as? [[String: Any]]
        else { return [] }
        return items.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            let itemType = JSONExtract.string(item, keys: ["itemtype"]) ?? "mod"
            let rawName = JSONExtract.string(item, keys: ["itemname"])
            let fallbackName = itemType == "course" ? "Tổng kết khóa học" : "Điểm thành phần"
            return LMSGradeItem(
                id: id,
                courseID: courseID,
                name: (rawName?.isEmpty == false ? rawName! : fallbackName),
                itemType: itemType,
                itemModule: JSONExtract.string(item, keys: ["itemmodule"]),
                gradeRaw: JSONExtract.double(item, keys: ["graderaw"]),
                gradeMax: JSONExtract.double(item, keys: ["grademax"]),
                gradeFormatted: JSONExtract.string(item, keys: ["gradeformatted"]) ?? "-",
                percentageFormatted: JSONExtract.string(item, keys: ["percentageformatted"]),
                feedbackHTML: JSONExtract.string(item, keys: ["feedback"])
            )
        }
    }

    private func fetchUpcomingEventsBestEffort() async -> [LMSCalendarEvent] {
        guard let raw = try? await callWS(function: "core_calendar_get_calendar_upcoming_view"),
              let dict = raw as? [String: Any],
              let events = dict["events"] as? [[String: Any]]
        else { return [] }
        return events.compactMap(parseCalendarEvent)
    }

    private func fetchActionEventsBestEffort() async -> [LMSCalendarEvent] {
        let fromSec = Int(Date().addingTimeInterval(-14 * 86_400).timeIntervalSince1970)
        guard let raw = try? await callWS(
            function: "core_calendar_get_action_events_by_timesort",
            params: [("timesortfrom", "\(fromSec)"), ("limitnum", "30")]
        ),
            let dict = raw as? [String: Any],
            let events = dict["events"] as? [[String: Any]]
        else { return [] }
        return events.compactMap(parseCalendarEvent)
    }

    private func fetchRecentItemsBestEffort() async -> [LMSRecentItem] {
        guard let raw = try? await callWS(
            function: "block_recentlyaccesseditems_get_recent_items",
            params: [("limit", "8")]
        ),
            let list = raw as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]),
                  let cid = JSONExtract.int(item, keys: ["courseid"]),
                  let cmid = JSONExtract.int(item, keys: ["cmid"])
            else { return nil }
            return LMSRecentItem(
                id: id,
                courseID: cid,
                cmid: cmid,
                modName: JSONExtract.string(item, keys: ["modname"]) ?? "resource",
                name: JSONExtract.string(item, keys: ["name"]) ?? "",
                courseName: JSONExtract.string(item, keys: ["coursename"]) ?? "",
                accessedAt: Self.unixDate(JSONExtract.int(item, keys: ["timeaccess"])),
                viewURL: JSONExtract.string(item, keys: ["viewurl"]).flatMap(URL.init(string:))
            )
        }
    }

    private func fetchNotificationsBestEffort(userID: Int) async -> (items: [LMSNotificationItem], unread: Int) {
        guard let raw = try? await callWS(
            function: "message_popup_get_popup_notifications",
            params: [("useridto", "\(userID)"), ("limit", "20"), ("offset", "0")]
        ),
            let dict = raw as? [String: Any]
        else { return ([], 0) }
        let unread = JSONExtract.int(dict, keys: ["unreadcount"]) ?? 0
        let list = (dict["notifications"] as? [[String: Any]] ?? []).compactMap { item -> LMSNotificationItem? in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            return LMSNotificationItem(
                id: id,
                subject: JSONExtract.string(item, keys: ["subject"]) ?? "Thông báo LMS",
                smallMessage: JSONExtract.string(item, keys: ["smallmessage"]) ?? "",
                fullMessageHTML: JSONExtract.string(item, keys: ["fullmessagehtml", "fullmessage"]),
                createdAt: Self.unixDate(JSONExtract.int(item, keys: ["timecreated"])),
                isRead: JSONExtract.bool(item, keys: ["read"]) ?? false,
                contextURL: JSONExtract.string(item, keys: ["contexturl"]).flatMap(URL.init(string:))
            )
        }
        return (list, unread)
    }

    private func fetchConversationsBestEffort(userID: Int) async -> (items: [LMSConversation], unread: Int) {
        async let convsRaw = try? await callWS(
            function: "core_message_get_conversations",
            params: [("userid", "\(userID)"), ("limitnum", "20"), ("limitfrom", "0")]
        )
        async let unreadRaw = try? await callWS(
            function: "core_message_get_unread_conversations_count",
            params: [("useridto", "\(userID)")]
        )

        let (convsAny, unreadAny) = await (convsRaw, unreadRaw)
        let unread = (unreadAny as? Int) ?? (unreadAny as? NSNumber)?.intValue ?? 0
        guard let dict = convsAny as? [String: Any],
              let list = dict["conversations"] as? [[String: Any]]
        else { return ([], unread) }

        let items: [LMSConversation] = list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            let members = item["members"] as? [[String: Any]] ?? []
            let peer = members.first(where: { JSONExtract.int($0, keys: ["id"]) != userID }) ?? members.first
            let peerName = JSONExtract.string(item, keys: ["name"])
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? peer.flatMap { JSONExtract.string($0, keys: ["fullname"]) }
                ?? "Hội thoại"
            let msgs = (item["messages"] as? [[String: Any]] ?? []).compactMap(parseMessageItem)
            return LMSConversation(
                id: id,
                peerID: peer.flatMap { JSONExtract.int($0, keys: ["id"]) },
                peerName: peerName,
                peerAvatarURL: peer.flatMap { JSONExtract.string($0, keys: ["profileimageurl"]) }.flatMap(URL.init(string:)),
                isRead: JSONExtract.bool(item, keys: ["isread"]) ?? true,
                unreadCount: JSONExtract.int(item, keys: ["unreadcount"]) ?? 0,
                lastMessageHTML: msgs.first?.textHTML,
                lastMessageAt: msgs.first?.createdAt,
                messages: msgs
            )
        }
        return (items, unread)
    }

    private func fetchForumsForCoursesBestEffort(courseIDs: [Int]) async -> [LMSForum] {
        guard !courseIDs.isEmpty else { return [] }
        let params = courseIDs.enumerated().map { ("courseids[\($0.offset)]", "\($0.element)") }
        guard let raw = try? await callWS(
            function: "mod_forum_get_forums_by_courses",
            params: params
        ),
            let list = raw as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            return LMSForum(
                id: id,
                cmid: JSONExtract.int(item, keys: ["cmid"]) ?? 0,
                courseID: JSONExtract.int(item, keys: ["course"]) ?? 0,
                name: JSONExtract.string(item, keys: ["name"]) ?? "Diễn đàn",
                type: JSONExtract.string(item, keys: ["type"]) ?? "general",
                introHTML: JSONExtract.string(item, keys: ["intro"]),
                discussionCount: JSONExtract.int(item, keys: ["numdiscussions"]) ?? 0,
                dueDate: Self.unixDate(JSONExtract.int(item, keys: ["duedate"])),
                cutoffDate: Self.unixDate(JSONExtract.int(item, keys: ["cutoffdate"]))
            )
        }
    }

    private func fetchForumsBestEffort(courseID: Int) async -> [LMSForum] {
        await fetchForumsForCoursesBestEffort(courseIDs: [courseID])
    }

    private func fetchPagesBestEffort(courseID: Int) async -> [LMSPageItem] {
        guard let raw = try? await callWS(
            function: "mod_page_get_pages_by_courses",
            params: [("courseids[0]", "\(courseID)")]
        ),
            let dict = raw as? [String: Any],
            let list = dict["pages"] as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            return LMSPageItem(
                id: id,
                cmid: JSONExtract.int(item, keys: ["coursemodule"]) ?? 0,
                courseID: courseID,
                name: JSONExtract.string(item, keys: ["name"]) ?? "Trang nội dung",
                contentHTML: JSONExtract.string(item, keys: ["content"]) ?? ""
            )
        }
    }

    private func fetchURLsBestEffort(courseID: Int) async -> [Int: URL] {
        guard let raw = try? await callWS(
            function: "mod_url_get_urls_by_courses",
            params: [("courseids[0]", "\(courseID)")]
        ),
            let dict = raw as? [String: Any],
            let list = dict["urls"] as? [[String: Any]]
        else { return [:] }
        var map: [Int: URL] = [:]
        for item in list {
            if let cmid = JSONExtract.int(item, keys: ["coursemodule"]),
               let ext = JSONExtract.string(item, keys: ["externalurl"]),
               let url = URL(string: ext)
            {
                map[cmid] = url
            }
        }
        return map
    }

    private func fetchParticipantsBestEffort(courseID: Int) async -> [LMSParticipant] {
        guard let raw = try? await callWS(
            function: "core_enrol_get_enrolled_users",
            params: [("courseid", "\(courseID)")]
        ),
            let list = raw as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id"]) else { return nil }
            let roles = (item["roles"] as? [[String: Any]] ?? [])
                .compactMap { JSONExtract.string($0, keys: ["shortname"]) }
            return LMSParticipant(
                id: id,
                fullName: JSONExtract.string(item, keys: ["fullname"]) ?? "",
                email: JSONExtract.string(item, keys: ["email"]),
                avatarURL: JSONExtract.string(item, keys: ["profileimageurl"]).flatMap(URL.init(string:)),
                roles: roles
            )
        }
    }

    // MARK: - Parsers

    private func parseSiteInfo(from dict: [String: Any]) -> LMSSiteInfo {
        LMSSiteInfo(
            siteName: JSONExtract.string(dict, keys: ["sitename"]) ?? "VAU LMS",
            userID: JSONExtract.int(dict, keys: ["userid"]) ?? 0,
            username: JSONExtract.string(dict, keys: ["username"]) ?? "",
            fullName: JSONExtract.string(dict, keys: ["fullname"]) ?? "",
            moodleRelease: JSONExtract.string(dict, keys: ["release"]),
            maxUploadBytes: JSONExtract.int(dict, keys: ["usermaxuploadfilesize"]) ?? 52_428_800
        )
    }

    private func parseCourse(from dict: [String: Any], merging existing: LMSCourse? = nil) -> LMSCourse? {
        guard let id = JSONExtract.int(dict, keys: ["id"]) else { return nil }
        let shortName = JSONExtract.string(dict, keys: ["shortname"]) ?? existing?.shortName ?? ""
        let fullName = JSONExtract.string(dict, keys: ["fullname", "fullnamedisplay"]) ?? existing?.fullName ?? shortName
        let rawImage = JSONExtract.string(dict, keys: ["courseimage"])
            ?? (dict["overviewfiles"] as? [[String: Any]])?.first.flatMap { JSONExtract.string($0, keys: ["fileurl"]) }
        return LMSCourse(
            id: id,
            idNumber: JSONExtract.string(dict, keys: ["idnumber"]) ?? existing?.idNumber,
            shortName: shortName,
            fullName: fullName,
            categoryName: JSONExtract.string(dict, keys: ["coursecategory"]) ?? existing?.categoryName,
            courseImageURL: rawImage.flatMap(URL.init(string:)) ?? existing?.courseImageURL,
            viewURL: JSONExtract.string(dict, keys: ["viewurl"]).flatMap(URL.init(string:)) ?? existing?.viewURL,
            startDate: Self.unixDate(JSONExtract.int(dict, keys: ["startdate"])) ?? existing?.startDate,
            endDate: Self.unixDate(JSONExtract.int(dict, keys: ["enddate"])) ?? existing?.endDate,
            moodleProgress: JSONExtract.double(dict, keys: ["progress"]) ?? existing?.moodleProgress,
            hasMoodleProgress: JSONExtract.bool(dict, keys: ["hasprogress"]) ?? existing?.hasMoodleProgress ?? false,
            isCompleted: JSONExtract.bool(dict, keys: ["completed"]) ?? existing?.isCompleted ?? false,
            isFavourite: JSONExtract.bool(dict, keys: ["isfavourite"]) ?? existing?.isFavourite ?? false,
            isHidden: JSONExtract.bool(dict, keys: ["hidden"]) ?? existing?.isHidden ?? false
        )
    }

    private func parseSection(
        from dict: [String: Any],
        completionByCMID: [Int: (tracking: Int, state: Int)],
        urlByCMID: [Int: URL]
    ) -> LMSCourseSection? {
        guard let id = JSONExtract.int(dict, keys: ["id"]) else { return nil }
        let modules = (dict["modules"] as? [[String: Any]] ?? []).compactMap { m -> LMSCourseModule? in
            guard let cmid = JSONExtract.int(m, keys: ["id"]) else { return nil }
            let modName = JSONExtract.string(m, keys: ["modname"]) ?? "resource"
            let rawContents = m["contents"] as? [[String: Any]] ?? []
            var files: [LMSFileItem] = []
            var contentExternalURL: URL?
            for c in rawContents {
                let cType = JSONExtract.string(c, keys: ["type"]) ?? ""
                if let urlStr = JSONExtract.string(c, keys: ["fileurl"]), let url = URL(string: urlStr) {
                    if cType == "url" {
                        contentExternalURL = url
                    } else if modName != "page" {
                        files.append(
                            LMSFileItem(
                                fileName: JSONExtract.string(c, keys: ["filename"]) ?? "Tệp đính kèm",
                                mimeType: JSONExtract.string(c, keys: ["mimetype"]),
                                fileSize: JSONExtract.int(c, keys: ["filesize"]),
                                fileURL: url,
                                modifiedAt: Self.unixDate(JSONExtract.int(c, keys: ["timemodified"]))
                            )
                        )
                    }
                }
            }
            let compData = m["completiondata"] as? [String: Any]
            let tracking = completionByCMID[cmid]?.tracking ?? JSONExtract.int(m, keys: ["completion"]) ?? 0
            let state = completionByCMID[cmid]?.state
                ?? compData.flatMap { JSONExtract.int($0, keys: ["state"]) }
                ?? 0
            return LMSCourseModule(
                id: cmid,
                instance: JSONExtract.int(m, keys: ["instance"]) ?? 0,
                modName: modName,
                name: JSONExtract.string(m, keys: ["name"]) ?? "",
                descriptionHTML: JSONExtract.string(m, keys: ["description"]),
                webURL: JSONExtract.string(m, keys: ["url"]).flatMap(URL.init(string:)),
                externalURL: urlByCMID[cmid] ?? contentExternalURL,
                completionTracking: tracking,
                completionState: state,
                files: files
            )
        }
        let hiddenByNum = (JSONExtract.int(dict, keys: ["hiddenbynumsections"]) ?? 0) != 0
        if hiddenByNum && modules.isEmpty {
            return nil
        }
        let isVisible = (JSONExtract.int(dict, keys: ["visible"]) ?? 1) != 0
        let isAvailable = JSONExtract.bool(dict, keys: ["uservisible"]) ?? true
        let availabilityInfoHTML = JSONExtract.string(dict, keys: ["availabilityinfo"])
        return LMSCourseSection(
            id: id,
            sectionNumber: JSONExtract.int(dict, keys: ["section"]) ?? 0,
            name: JSONExtract.string(dict, keys: ["name"]) ?? "Chủ đề",
            summaryHTML: JSONExtract.string(dict, keys: ["summary"]),
            modules: modules,
            isVisible: isVisible,
            isAvailable: isAvailable,
            availabilityInfoHTML: availabilityInfoHTML
        )
    }

    private func parseAssignment(
        from dict: [String: Any],
        courseID: Int,
        courseName: String
    ) -> LMSAssignment? {
        guard let id = JSONExtract.int(dict, keys: ["id"]) else { return nil }
        let configs = dict["configs"] as? [[String: Any]] ?? []
        var allowFile = false
        var allowOnlineText = false
        var maxFiles = 5
        for cfg in configs {
            let plugin = JSONExtract.string(cfg, keys: ["plugin"]) ?? ""
            let subtype = JSONExtract.string(cfg, keys: ["subtype"]) ?? ""
            let name = JSONExtract.string(cfg, keys: ["name"]) ?? ""
            let val = JSONExtract.string(cfg, keys: ["value"]) ?? ""
            guard subtype == "assignsubmission" else { continue }
            if plugin == "file" && name == "enabled" && val == "1" { allowFile = true }
            if plugin == "onlinetext" && name == "enabled" && val == "1" { allowOnlineText = true }
            if plugin == "file" && name == "maxfilesubmissions", let parsed = Int(val) { maxFiles = parsed }
        }
        if !allowFile && !allowOnlineText { allowFile = true }

        let introFiles: [LMSFileItem] = (dict["introattachments"] as? [[String: Any]] ?? []).compactMap { f in
            guard let urlStr = JSONExtract.string(f, keys: ["fileurl"]),
                  let url = URL(string: urlStr)
            else { return nil }
            return LMSFileItem(
                fileName: JSONExtract.string(f, keys: ["filename"]) ?? "Tệp đính kèm",
                mimeType: JSONExtract.string(f, keys: ["mimetype"]),
                fileSize: JSONExtract.int(f, keys: ["filesize"]),
                fileURL: url,
                modifiedAt: Self.unixDate(JSONExtract.int(f, keys: ["timemodified"]))
            )
        }

        return LMSAssignment(
            id: id,
            cmid: JSONExtract.int(dict, keys: ["cmid"]) ?? 0,
            courseID: courseID,
            courseName: courseName,
            name: JSONExtract.string(dict, keys: ["name"]) ?? "Bài tập",
            introHTML: JSONExtract.string(dict, keys: ["intro"]),
            dueDate: Self.unixDate(JSONExtract.int(dict, keys: ["duedate"])),
            cutoffDate: Self.unixDate(JSONExtract.int(dict, keys: ["cutoffdate"])),
            allowSubmissionsFromDate: Self.unixDate(JSONExtract.int(dict, keys: ["allowsubmissionsfromdate"])),
            maxGrade: JSONExtract.double(dict, keys: ["grade"]) ?? 100,
            allowFileSubmission: allowFile,
            allowOnlineText: allowOnlineText,
            maxFiles: maxFiles,
            introAttachments: introFiles
        )
    }

    private func parseAssignmentStatus(from dict: [String: Any]) -> AssignmentStatusPatch {
        var patch = AssignmentStatusPatch()
        if let last = dict["lastattempt"] as? [String: Any] {
            patch.canEdit = JSONExtract.bool(last, keys: ["canedit"]) ?? false
            patch.canSubmit = JSONExtract.bool(last, keys: ["cansubmit"]) ?? false
            patch.isLocked = JSONExtract.bool(last, keys: ["locked"]) ?? false
            patch.submissionsEnabled = JSONExtract.bool(last, keys: ["submissionsenabled"]) ?? true
            patch.gradingStatus = JSONExtract.string(last, keys: ["gradingstatus"])

            let sub = (last["submission"] as? [String: Any])
                ?? (last["teamsubmission"] as? [String: Any])
            if let sub {
                let rawStatus = (JSONExtract.string(sub, keys: ["status"]) ?? "").lowercased()
                switch rawStatus {
                case "submitted": patch.status = .submitted
                case "draft": patch.status = .draft
                default: patch.status = .notSubmitted
                }
                if patch.status == .submitted || patch.status == .draft {
                    patch.submittedAt = Self.unixDate(JSONExtract.int(sub, keys: ["timemodified"]))
                        ?? Self.unixDate(JSONExtract.int(sub, keys: ["timecreated"]))
                }
                for plugin in (sub["plugins"] as? [[String: Any]] ?? []) {
                    let pType = JSONExtract.string(plugin, keys: ["type"]) ?? ""
                    if pType == "file" {
                        for area in (plugin["fileareas"] as? [[String: Any]] ?? []) {
                            for f in (area["files"] as? [[String: Any]] ?? []) {
                                if let urlStr = JSONExtract.string(f, keys: ["fileurl"]),
                                   let url = URL(string: urlStr)
                                {
                                    patch.submittedFiles.append(
                                        LMSFileItem(
                                            fileName: JSONExtract.string(f, keys: ["filename"]) ?? "Bài nộp",
                                            mimeType: JSONExtract.string(f, keys: ["mimetype"]),
                                            fileSize: JSONExtract.int(f, keys: ["filesize"]),
                                            fileURL: url,
                                            modifiedAt: Self.unixDate(JSONExtract.int(f, keys: ["timemodified"]))
                                        )
                                    )
                                }
                            }
                        }
                    } else if pType == "onlinetext" {
                        if let fields = plugin["editorfields"] as? [[String: Any]],
                           let text = fields.first.flatMap({ JSONExtract.string($0, keys: ["text"]) }),
                           !text.isEmpty
                        {
                            patch.submittedOnlineText = text
                        }
                    }
                }
            }
        }
        if let feedback = dict["feedback"] as? [String: Any] {
            patch.gradeDisplay = JSONExtract.string(feedback, keys: ["gradefordisplay"])
            for plugin in (feedback["plugins"] as? [[String: Any]] ?? []) {
                if let fields = plugin["editorfields"] as? [[String: Any]],
                   let text = fields.first.flatMap({ JSONExtract.string($0, keys: ["text"]) }),
                   !text.isEmpty
                {
                    patch.feedbackHTML = text
                }
            }
        }
        return patch
    }

    private func parseQuizAttempts(from raw: Any?) -> [LMSQuizAttempt] {
        guard let dict = raw as? [String: Any],
              let list = dict["attempts"] as? [[String: Any]]
        else { return [] }
        return list.compactMap(parseSingleQuizAttempt)
    }

    private func parseSingleQuizAttempt(from dict: [String: Any]) -> LMSQuizAttempt? {
        guard let id = JSONExtract.int(dict, keys: ["id"]) else { return nil }
        return LMSQuizAttempt(
            id: id,
            attemptNumber: JSONExtract.int(dict, keys: ["attempt"]) ?? 1,
            state: JSONExtract.string(dict, keys: ["state"]) ?? "inprogress",
            timeStart: Self.unixDate(JSONExtract.int(dict, keys: ["timestart"])),
            timeFinish: Self.unixDate(JSONExtract.int(dict, keys: ["timefinish"])),
            sumGrades: JSONExtract.double(dict, keys: ["sumgrades"])
        )
    }

    private func parseQuizQuestionSlot(from dict: [String: Any]) -> LMSQuizQuestionSlot? {
        guard let slot = JSONExtract.int(dict, keys: ["slot"]) else { return nil }
        let html = JSONExtract.string(dict, keys: ["html"]) ?? ""
        let seqMatch = html.firstMatch(of: #/<input[^>]*name=["']([^"']*:sequencecheck)["'][^>]*value=["']([^"']*)["']/#.ignoresCase())
        let seqName = seqMatch.map { String($0.output.1) }
        let seqVal = seqMatch.map { String($0.output.2) }

        var choices: [LMSQuizChoiceOption] = []
        let inputPattern = #/<input[^>]*type=["'](radio|checkbox)["'][^>]*>/#.ignoresCase()
        let namePattern = #/name=["']([^"']+)["']/#.ignoresCase()
        let valuePattern = #/value=["']([^"']*)["']/#.ignoresCase()
        let idPattern = #/id=["']([^"']+)["']/#.ignoresCase()

        for m in html.matches(of: inputPattern) {
            let tag = String(m.0)
            let isMulti = String(m.output.1).lowercased() == "checkbox"
            guard let nameM = tag.firstMatch(of: namePattern),
                  let valM = tag.firstMatch(of: valuePattern)
            else { continue }
            let inputName = String(nameM.output.1)
            let inputVal = String(valM.output.1)
            if inputVal == "-1" { continue }
            let inputID = tag.firstMatch(of: idPattern).map { String($0.output.1) } ?? "\(slot)-\(inputName)-\(inputVal)"
            let isChecked = tag.lowercased().contains("checked")
            var labelText = inputVal
            if let labelRegex = try? NSRegularExpression(
                pattern: "<label[^>]*for=[\"']\(NSRegularExpression.escapedPattern(for: inputID))[\"'][^>]*>([\\s\\S]*?)</label>",
                options: [.caseInsensitive]
            ),
                let lm = labelRegex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                let range = Range(lm.range(at: 1), in: html)
            {
                let parsed = LMSHTMLFormatter.plainText(from: String(html[range]))
                if !parsed.isEmpty { labelText = parsed }
            }
            choices.append(
                LMSQuizChoiceOption(
                    id: inputID,
                    name: inputName,
                    value: inputVal,
                    label: labelText,
                    isMultiple: isMulti,
                    isSelected: isChecked
                )
            )
        }

        let answerName = choices.first?.name
            ?? html.firstMatch(of: #/<input[^>]*name=["']([^"']*:answer)["']/#.ignoresCase()).map { String($0.output.1) }

        return LMSQuizQuestionSlot(
            slot: slot,
            type: JSONExtract.string(dict, keys: ["type"]) ?? "multichoice",
            page: JSONExtract.int(dict, keys: ["page"]) ?? 0,
            html: html,
            sequenceCheckName: seqName,
            sequenceCheckValue: seqVal,
            answerFieldName: answerName,
            choices: choices
        )
    }

    private func parseCalendarEvent(from dict: [String: Any]) -> LMSCalendarEvent? {
        guard let id = JSONExtract.int(dict, keys: ["id"]),
              let startEpoch = JSONExtract.int(dict, keys: ["timestart", "timesort"]),
              let startDate = Self.unixDate(startEpoch)
        else { return nil }
        let courseDict = dict["course"] as? [String: Any]
        let actionDict = dict["action"] as? [String: Any]
        return LMSCalendarEvent(
            id: id,
            name: JSONExtract.string(dict, keys: ["name"]) ?? "Sự kiện LMS",
            moduleName: JSONExtract.string(dict, keys: ["modulename"]),
            instance: JSONExtract.int(dict, keys: ["instance"]),
            courseID: courseDict.flatMap { JSONExtract.int($0, keys: ["id"]) },
            courseName: courseDict.flatMap { JSONExtract.string($0, keys: ["fullname", "shortname"]) },
            startDate: startDate,
            durationSeconds: JSONExtract.int(dict, keys: ["timeduration"]) ?? 0,
            isOverdue: JSONExtract.bool(dict, keys: ["overdue"]) ?? false,
            actionName: actionDict.flatMap { JSONExtract.string($0, keys: ["name"]) },
            webURL: JSONExtract.string(dict, keys: ["url"]).flatMap(URL.init(string:))
        )
    }

    private func parseMessageItem(from dict: [String: Any]) -> LMSMessageItem? {
        guard let id = JSONExtract.int(dict, keys: ["id"]) else { return nil }
        return LMSMessageItem(
            id: id,
            senderID: JSONExtract.int(dict, keys: ["useridfrom"]) ?? 0,
            textHTML: JSONExtract.string(dict, keys: ["text"]) ?? "",
            createdAt: Self.unixDate(JSONExtract.int(dict, keys: ["timecreated"]))
        )
    }

    public static func parseAttendanceHTML(_ html: String, cmid: Int, baseURL: URL) -> LMSAttendanceReport {
        let stripped = html
            .replacingOccurrences(of: "(?is)<script[\\s\\S]*?</script>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style[\\s\\S]*?</style>", with: "", options: .regularExpression)

        var sessions: [LMSAttendanceSessionRow] = []
        var taken: String?
        var points: String?
        var percentage: String?

        let rowPattern = #/<tr[^>]*>([\s\S]*?)</tr>/#.ignoresCase()
        let cellPattern = #/<t[dh][^>]*>([\s\S]*?)</t[dh]>/#.ignoresCase()
        let submitHrefPattern = #/href=["']([^"']*attendance\.php\?[^"']+)["']/#.ignoresCase()

        for (idx, rowMatch) in stripped.matches(of: rowPattern).enumerated() {
            let rowHTML = String(rowMatch.output.1)
            let cells = rowHTML.matches(of: cellPattern).map { LMSHTMLFormatter.plainText(from: String($0.output.1)) }
            guard !cells.isEmpty else { continue }

            if cells.count == 2 {
                let key = cells[0].lowercased()
                if key.contains("taken sessions") || key.contains("số buổi đã") {
                    taken = cells[1]
                } else if key.contains("points over taken") || key.contains("điểm các buổi") {
                    points = cells[1]
                } else if key.contains("percentage over taken") || key.contains("tỷ lệ") {
                    percentage = cells[1]
                }
                continue
            }

            if cells.count >= 4 {
                let firstLower = cells[0].lowercased()
                if firstLower == "ngày" || firstLower == "date" { continue }
                let submitURL = rowHTML.firstMatch(of: submitHrefPattern)
                    .map { LMSHTMLFormatter.decodeEntities(String($0.output.1)) }
                    .flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
                sessions.append(
                    LMSAttendanceSessionRow(
                        id: "att-\(cmid)-\(idx)",
                        dateText: cells[0],
                        description: cells[1],
                        status: cells[2],
                        points: cells[3],
                        remarks: cells.count > 4 && !cells[4].isEmpty ? cells[4] : nil,
                        selfSubmitURL: submitURL
                    )
                )
            }
        }

        return LMSAttendanceReport(
            cmid: cmid,
            takenSessions: taken,
            pointsSummary: points,
            percentageSummary: percentage,
            sessions: sessions
        )
    }

    private static func unixDate(_ epoch: Int?) -> Date? {
        guard let epoch, epoch > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(epoch))
    }

    private static func formEncoded(_ pairs: [(String, String)]) -> Data {
        let joined = pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: formUnreserved) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: formUnreserved) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(joined.utf8)
    }
}
