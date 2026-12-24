import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("LMSEndpoints")
struct LMSEndpointsTests {
    private func formParams(from request: HTTPRequest) -> [String: String] {
        guard let body = request.body, let str = String(data: body, encoding: .utf8) else {
            return [:]
        }
        var out: [String: String] = [:]
        for pair in str.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                let key = parts[0].removingPercentEncoding ?? parts[0]
                let val = parts[1].removingPercentEncoding ?? parts[1]
                out[key] = val
            }
        }
        return out
    }

    private func jsonResponse(_ obj: Any, status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return HTTPResponse(statusCode: status, headers: ["Content-Type": "application/json"], body: data)
    }

    @Test func loadsDashboardOverviewWithTokenRefreshAndComputesRealProgress() async throws {
        let mock = MockHTTPTransport()
        actor RefreshTracker {
            var count = 0
            var isRefreshed = false
            func refresh() {
                count += 1
                isRefreshed = true
            }
        }
        let tracker = RefreshTracker()

        let staleCreds = LMSSessionCredentials(
            wsToken: "stale-token-1111",
            cookieHeader: "MoodleSession=stale-cookie",
            sesskey: "oldkey",
            userID: 9001
        )
        let freshCreds = LMSSessionCredentials(
            wsToken: "fresh-token-2222",
            cookieHeader: "MoodleSession=fresh-cookie",
            sesskey: "newkey",
            userID: 9001
        )

        let endpoints = LMSEndpoints(
            client: HTTPClient(transport: mock),
            credentialProvider: { forceRefresh in
                if forceRefresh {
                    await tracker.refresh()
                    return freshCreds.encodedHeaderPayload()
                }
                if await tracker.isRefreshed {
                    return freshCreds.encodedHeaderPayload()
                }
                return staleCreds.encodedHeaderPayload()
            }
        )

        let futureEpoch = Int(Date().addingTimeInterval(3600 * 6).timeIntervalSince1970)
        let pastEpoch = Int(Date().addingTimeInterval(-3600 * 48).timeIntervalSince1970)

        await mock.setHandler { req in
            let params = formParams(from: req)
            if params["wstoken"] == "stale-token-1111" {
                return jsonResponse([
                    "exception": "moodle_exception",
                    "errorcode": "invalidtoken",
                    "message": "Invalid token - token not found",
                ])
            }
            #expect(params["wstoken"] == "fresh-token-2222")

            switch params["wsfunction"] {
            case "core_webservice_get_site_info":
                return jsonResponse([
                    "sitename": "Hệ thống học tập trực tuyến VAU",
                    "username": "2670000001",
                    "fullname": "Nguyễn Văn A",
                    "userid": 9001,
                    "release": "4.5+ (Build: 20241011)",
                    "mobilecssurl": "",
                ])

            case "core_enrol_get_users_courses":
                return jsonResponse([
                    [
                        "id": 101,
                        "shortname": "2627HK2_010151100416",
                        "fullname": "[010151100416] - Lập trình cơ bản - 26FT003 (HK2-2627)",
                        "idnumber": "45203",
                        "isfavourite": true,
                        "progress": NSNull(),
                        "startdate": 1796000000,
                        "enddate": 1806000000,
                        "lastaccess": 1797900000,
                    ],
                    [
                        "id": 102,
                        "shortname": "2627HK1_010110000103",
                        "fullname": "[010110000103] - Triết học Mác - Lênin - 26IT202 (HK1-2627)",
                        "idnumber": "41100",
                        "isfavourite": false,
                        "progress": 80.0,
                        "startdate": 1785000000,
                        "enddate": 1795000000,
                    ],
                ])

            case "core_course_get_enrolled_courses_by_timeline_classification":
                return jsonResponse([
                    "courses": [
                        [
                            "id": 101,
                            "shortname": "2627HK2_010151100416",
                            "fullname": "[010151100416] - Lập trình cơ bản - 26FT003 (HK2-2627)",
                            "coursecategory": "HK 2 (2026-2027)",
                            "isfavourite": true,
                        ],
                        [
                            "id": 102,
                            "shortname": "2627HK1_010110000103",
                            "fullname": "[010110000103] - Triết học Mác - Lênin - 26IT202 (HK1-2627)",
                            "coursecategory": "HK 1 (2026-2027)",
                            "isfavourite": false,
                        ],
                    ],
                ])

            case "mod_assign_get_assignments":
                return jsonResponse([
                    "courses": [
                        [
                            "id": 101,
                            "fullname": "[010151100416] - Lập trình cơ bản - 26FT003 (HK2-2627)",
                            "assignments": [
                                [
                                    "id": 501,
                                    "cmid": 5001,
                                    "name": "Lab 1 - Cài đặt môi trường",
                                    "intro": "<p>Nộp mã nguồn bài tập thực hành.</p>",
                                    "duedate": pastEpoch,
                                    "grade": 10,
                                    "configs": [
                                        ["plugin": "file", "name": "enabled", "value": "1"],
                                        ["plugin": "onlinetext", "name": "enabled", "value": "1"],
                                    ],
                                ],
                                [
                                    "id": 502,
                                    "cmid": 5002,
                                    "name": "Lab 2 - Cấu trúc điều khiển",
                                    "intro": "<p>Hoàn thành bài 1-4.</p>",
                                    "duedate": futureEpoch,
                                    "grade": 10,
                                    "configs": [
                                        ["plugin": "file", "name": "enabled", "value": "1"],
                                    ],
                                ],
                            ],
                        ],
                    ],
                ])

            case "mod_assign_get_submission_status":
                if params["assignid"] == "501" {
                    return jsonResponse([
                        "lastattempt": [
                            "submission": [
                                "status": "submitted",
                                "plugins": [
                                    [
                                        "type": "file",
                                        "fileareas": [
                                            [
                                                "area": "submission_files",
                                                "files": [
                                                    [
                                                        "filename": "lab1.pdf",
                                                        "fileurl": "https://lms.vau.edu.vn/webservice/pluginfile.php/10/assignsubmission_file/submission_files/1/lab1.pdf",
                                                        "filesize": 12040,
                                                        "mimetype": "application/pdf",
                                                    ],
                                                ],
                                            ],
                                        ],
                                    ],
                                ],
                            ],
                            "gradingstatus": "graded",
                            "canedit": false,
                            "cansubmit": false,
                        ],
                        "feedback": [
                            "gradefordisplay": "9.50 / 10.00",
                            "plugins": [
                                [
                                    "type": "comments",
                                    "editorfields": [
                                        ["text": "<p>Rất tốt!</p>"],
                                    ],
                                ],
                            ],
                        ],
                    ])
                }
                return jsonResponse([
                    "lastattempt": [
                        "submission": ["status": "new"],
                        "gradingstatus": "notgraded",
                        "canedit": true,
                        "cansubmit": true,
                    ],
                ])

            case "mod_quiz_get_quizzes_by_courses":
                return jsonResponse([
                    "quizzes": [
                        [
                            "id": 701,
                            "coursemodule": 7001,
                            "course": 101,
                            "name": "Kiểm tra chương 1",
                            "timeclose": futureEpoch,
                            "timelimit": 900,
                            "attempts": 2,
                            "grade": 10,
                        ],
                    ],
                ])

            case "mod_quiz_get_user_attempts":
                return jsonResponse([
                    "attempts": [
                        [
                            "id": 8801,
                            "attempt": 1,
                            "state": "finished",
                            "timestart": pastEpoch,
                            "timefinish": pastEpoch + 600,
                            "sumgrades": 8.5,
                        ],
                    ],
                ])

            case "mod_quiz_get_user_best_grade":
                return jsonResponse(["hasgrade": true, "grade": 8.5])

            case "mod_quiz_get_quiz_access_information":
                return jsonResponse(["canattempt": true, "preventaccessreasons": []])

            case "gradereport_overview_get_course_grades":
                return jsonResponse([
                    "grades": [
                        ["courseid": 101, "grade": "9.00", "rawgrade": "9.00"],
                    ],
                ])

            case "core_calendar_get_calendar_upcoming_view":
                return jsonResponse([
                    "events": [
                        [
                            "id": 9101,
                            "name": "Lab 2 - Cấu trúc điều khiển đến hạn",
                            "modulename": "assign",
                            "instance": 502,
                            "course": ["id": 101, "fullname": "[010151100416] - Lập trình cơ bản - 26FT003 (HK2-2627)"],
                            "timestart": futureEpoch,
                            "timeduration": 0,
                        ],
                    ],
                ])

            case "core_calendar_get_action_events_by_timesort":
                return jsonResponse(["events": []])

            case "block_recentlyaccesseditems_get_recent_items":
                return jsonResponse([
                    [
                        "id": 1,
                        "courseid": 101,
                        "cmid": 5002,
                        "modname": "assign",
                        "name": "Lab 2 - Cấu trúc điều khiển",
                        "coursename": "[010151100416] - Lập trình cơ bản - 26FT003 (HK2-2627)",
                        "timeaccess": pastEpoch,
                    ],
                ])

            case "message_popup_get_popup_notifications":
                return jsonResponse([
                    "unreadcount": 2,
                    "notifications": [
                        [
                            "id": 301,
                            "subject": "Đã chấm điểm Lab 1",
                            "smallmessage": "Giảng viên đã chấm 9.50/10",
                            "timecreated": pastEpoch,
                            "read": false,
                        ],
                    ],
                ])

            case "core_message_get_conversations":
                return jsonResponse([
                    "conversations": [
                        [
                            "id": 401,
                            "isread": false,
                            "unreadcount": 1,
                            "members": [
                                ["id": 9001, "fullname": "Nguyễn Văn A"],
                                ["id": 2002, "fullname": "TS. Trần Minh B"],
                            ],
                            "messages": [
                                ["id": 4001, "useridfrom": 2002, "text": "<p>Nhớ nộp Lab 2 đúng hạn nhé.</p>", "timecreated": pastEpoch],
                            ],
                        ],
                    ],
                ])

            case "core_message_get_unread_conversations_count":
                return HTTPResponse(statusCode: 200, body: Data("1".utf8))

            default:
                return jsonResponse([:])
            }
        }

        let overview = try await endpoints.fetchDashboardOverview()
        #expect(await tracker.count == 1)
        #expect(overview.siteInfo.userID == 9001)
        #expect(overview.courses.count == 2)

        let activeCourse = try #require(overview.courses.first(where: { $0.id == 101 }))
        #expect(activeCourse.cleanTitle == "Lập trình cơ bản")
        #expect(activeCourse.courseCode == "010151100416")
        #expect(activeCourse.semesterTag == "HK2 26-27")
        #expect(activeCourse.matches(identifier: "010151100416"))
        #expect(activeCourse.matches(identifier: "45203"))
        #expect(activeCourse.matches(identifier: "101"))
        #expect(activeCourse.completedAssessments == 2) // 1 submitted assign + 1 finished quiz
        #expect(activeCourse.totalAssessments == 3) // 2 assigns + 1 quiz

        let summary = overview.makeProgressSummary()
        #expect(summary.totalTasks == 3)
        #expect(summary.completedTasks == 2)
        #expect(summary.pendingTasks == 1)
        #expect(summary.percentageInt == 67)
        #expect(summary.activeSemesterLabel == "HK2 26-27")
        #expect(summary.activeCoursesCount == 1)
        #expect(summary.unreadMessagesCount == 1)
        #expect(summary.unreadNotificationsCount == 2)
        #expect(summary.nextEvent?.id == 9101)
    }

    @Test func fetchesCourseDetailWithoutBrokenMSTeamsWSAndParsesAllModuleTypes() async throws {
        let mock = MockHTTPTransport()
        actor CalledFunctions {
            var list: [String] = []
            func append(_ fn: String) { list.append(fn) }
        }
        let called = CalledFunctions()

        let creds = LMSSessionCredentials(wsToken: "tok-123", cookieHeader: "MoodleSession=abc", userID: 9001)
        let endpoints = LMSEndpoints(
            client: HTTPClient(transport: mock),
            credentialProvider: { _ in creds.encodedHeaderPayload() }
        )

        await mock.setHandler { req in
            let params = formParams(from: req)
            let fn = params["wsfunction"] ?? ""
            await called.append(fn)
            switch fn {
            case "core_course_get_contents":
                return jsonResponse([
                    [
                        "id": 10,
                        "section": 0,
                        "name": "Thông tin chung",
                        "modules": [
                            [
                                "id": 1001,
                                "instance": 50,
                                "modname": "resource",
                                "name": "Đề cương môn học",
                                "completion": 1,
                                "completiondata": ["state": 1, "isautomatic": false],
                                "contents": [
                                    [
                                        "filename": "syllabus.pdf",
                                        "fileurl": "https://lms.vau.edu.vn/webservice/pluginfile.php/1/mod_resource/content/1/syllabus.pdf",
                                        "filesize": 204800,
                                        "mimetype": "application/pdf",
                                    ],
                                ],
                            ],
                            [
                                "id": 1002,
                                "instance": 51,
                                "modname": "msteams",
                                "name": "Phòng học trực tuyến MS Teams",
                                "url": "https://lms.vau.edu.vn/mod/msteams/view.php?id=1002",
                            ],
                            [
                                "id": 1003,
                                "instance": 52,
                                "modname": "attendance",
                                "name": "Điểm danh lớp học",
                            ],
                        ],
                    ],
                    [
                        "id": 11,
                        "section": 1,
                        "name": "Buổi 2 (31/12/2026): Chương 1 + Chương 2",
                        "visible": 1,
                        "uservisible": true,
                        "hiddenbynumsections": 0,
                        "modules": [],
                    ],
                    [
                        "id": 12,
                        "section": 2,
                        "name": "Buổi 5 (21/01/2027): Chương 4 - Assembly",
                        "visible": 0,
                        "uservisible": true,
                        "hiddenbynumsections": 0,
                        "modules": [],
                    ],
                ])
            case "mod_assign_get_assignments":
                return jsonResponse(["courses": []])
            case "mod_quiz_get_quizzes_by_courses":
                return jsonResponse(["quizzes": []])
            case "mod_forum_get_forums_by_courses":
                return jsonResponse([
                    ["id": 201, "cmid": 2001, "name": "Thông báo của giảng viên", "type": "news", "numdiscussions": 2],
                ])
            case "mod_page_get_pages_by_courses":
                return jsonResponse([
                    "pages": [
                        ["id": 301, "coursemodule": 3001, "name": "Hướng dẫn thực hành", "content": "<p>Đọc kỹ đề bài.</p>"],
                    ],
                ])
            case "gradereport_user_get_grade_items":
                return jsonResponse([
                    "usergrades": [
                        [
                            "gradeitems": [
                                ["id": 901, "itemname": "Lab 1", "itemtype": "mod", "itemmodule": "assign", "graderaw": 9.5, "grademax": 10.0, "gradeformatted": "9.50", "percentageformatted": "95.00 %"],
                                ["id": 902, "itemname": NSNull(), "itemtype": "course", "graderaw": 9.5, "grademax": 10.0, "gradeformatted": "9.50"],
                            ],
                        ],
                    ],
                ])
            case "core_enrol_get_enrolled_users":
                return jsonResponse([
                    ["id": 2002, "fullname": "Hoàng Thanh Lâm", "email": "lam@vau.edu.vn", "roles": [["shortname": "editingteacher"]]],
                    ["id": 9001, "fullname": "Nguyễn Văn A", "roles": [["shortname": "student"]]],
                ])
            default:
                return jsonResponse([:])
            }
        }

        let course = LMSCourse(id: 101, shortName: "2627HK2_010151100416", fullName: "[010151100416] - Lập trình cơ bản (HK2-2627)")
        let detail = try await endpoints.fetchCourseDetail(course: course, userID: 9001)

        let functions = await called.list
        #expect(!functions.contains("mod_msteams_get_msteams_by_courses"))
        #expect(detail.sections.count == 3)
        #expect(detail.sections[0].modules.count == 3)
        #expect(detail.sections[1].modules.isEmpty)
        #expect(!detail.sections[1].isNotYetOpen)
        #expect(detail.sections[2].modules.isEmpty)
        #expect(detail.sections[2].isNotYetOpen)
        #expect(detail.sections[0].modules[0].files.first?.fileName == "syllabus.pdf")
        #expect(detail.sections[0].modules[0].isCompleted == true)
        #expect(detail.forums.count == 1)
        #expect(detail.pages.count == 1)
        #expect(detail.gradeItems.count == 2)
        #expect(detail.teachers.count == 1)
        #expect(detail.teachers.first?.fullName == "Hoàng Thanh Lâm")
        #expect(detail.participantCount == 2)
    }

    @Test func parsesAttendanceHTMLAndSendsSessionCookie() async throws {
        let mock = MockHTTPTransport()
        let creds = LMSSessionCredentials(wsToken: "tok-123", cookieHeader: "MoodleSession=live-session-xyz", userID: 9001)

        let html = """
        <html><body>
        <table class="generaltable attwidth boxaligncenter">
          <thead><tr><th>Ngày</th><th>Mô tả</th><th>Trạng thái</th><th>Điểm</th><th>Ghi chú</th></tr></thead>
          <tbody>
            <tr><td>Thứ Tư 23/12/2026 12:00 - 15:35</td><td>Buổi thực hành 1</td><td>Có mặt</td><td>2 / 2</td><td>Đúng giờ</td></tr>
            <tr><td>Thứ Tư 30/12/2026 12:00 - 15:35</td><td>Buổi thực hành 2</td><td><a href="/mod/attendance/attendance.php?sessid=77&amp;sesskey=abc">Ghi nhận điểm danh</a></td><td>?</td><td></td></tr>
          </tbody>
        </table>
        <table class="attlist">
          <tr><td>Số buổi đã diễn ra:</td><td>1</td></tr>
          <tr><td>Điểm các buổi đã diễn ra:</td><td>2 / 2</td></tr>
          <tr><td>Tỷ lệ phần trăm:</td><td>100.0%</td></tr>
        </table>
        </body></html>
        """

        await mock.setHandler { req in
            #expect(req.url.path == "/mod/attendance/view.php")
            #expect(req.followRedirects == false)
            if req.headers["Cookie"] == "MoodleSession=expired-cookie" {
                return HTTPResponse(
                    statusCode: 303,
                    headers: ["Location": "https://lms.vau.edu.vn/login/index.php"],
                    body: Data()
                )
            }
            #expect(req.headers["Cookie"] == "MoodleSession=live-session-xyz")
            return HTTPResponse(statusCode: 200, headers: ["Content-Type": "text/html"], body: Data(html.utf8))
        }

        let staleCreds = LMSSessionCredentials(wsToken: "tok-123", cookieHeader: "MoodleSession=expired-cookie", userID: 9001)
        let retryingEndpoints = LMSEndpoints(
            client: HTTPClient(transport: mock),
            credentialProvider: { forceRefresh in
                forceRefresh ? creds.encodedHeaderPayload() : staleCreds.encodedHeaderPayload()
            }
        )

        let report = try await retryingEndpoints.fetchAttendanceReport(cmid: 1003)
        #expect(report.cmid == 1003)
        #expect(report.takenSessions == "1")
        #expect(report.pointsSummary == "2 / 2")
        #expect(report.percentageSummary == "100.0%")
        #expect(report.sessions.count == 2)
        #expect(report.sessions[0].status == "Có mặt")
        #expect(report.sessions[0].remarks == "Đúng giờ")
        #expect(report.sessions[1].selfSubmitURL?.absoluteString == "https://lms.vau.edu.vn/mod/attendance/attendance.php?sessid=77&sesskey=abc")
    }

    @Test func handlesAssignmentUploadSubmissionQuizRunnerForumsAndMessages() async throws {
        let mock = MockHTTPTransport()
        let creds = LMSSessionCredentials(wsToken: "tok-run", cookieHeader: "MoodleSession=abc", userID: 9001)
        let endpoints = LMSEndpoints(
            client: HTTPClient(transport: mock),
            credentialProvider: { _ in creds.encodedHeaderPayload() }
        )

        await mock.setHandler { req in
            if req.url.path == "/webservice/upload.php" {
                return jsonResponse([["itemid": 555777, "filename": "report.pdf"]])
            }
            let params = formParams(from: req)
            switch params["wsfunction"] {
            case "mod_assign_save_submission":
                #expect(params["assignmentid"] == "502")
                #expect(params["plugindata[files_filemanager]"] == "555777")
                #expect(params["plugindata[onlinetext_editor][text]"] == "<p>Nộp bài</p>")
                return jsonResponse([])

            case "mod_assign_submit_for_grading":
                #expect(params["acceptsubmissionstatement"] == "1")
                return jsonResponse([])

            case "mod_quiz_start_attempt":
                return jsonResponse([
                    "attempt": ["id": 9901, "attempt": 2, "state": "inprogress", "timestart": 1797900000],
                ])

            case "mod_quiz_get_attempt_data":
                let qHTML = """
                <div class="qtext"><p>Ngôn ngữ Swift chạy trên nền tảng nào?</p></div>
                <input type="hidden" name="q9901:1_:sequencecheck" value="1" />
                <input type="radio" name="q9901:1_answer" value="0" id="q1_opt0" />
                <label for="q1_opt0">A. Apple Platforms &amp; Linux</label>
                <input type="radio" name="q9901:1_answer" value="1" id="q1_opt1" />
                <label for="q1_opt1">B. Chỉ chạy trình duyệt</label>
                """
                return jsonResponse([
                    "nextpage": -1,
                    "questions": [
                        ["slot": 1, "type": "multichoice", "page": 0, "html": qHTML],
                    ],
                ])

            case "mod_quiz_process_attempt":
                #expect(params["finishattempt"] == "1")
                #expect(params["data[0][name]"] == "q9901:1_answer")
                #expect(params["data[0][value]"] == "0")
                return jsonResponse(["state": "finished"])

            case "mod_forum_get_forum_discussions":
                return jsonResponse([
                    "discussions": [
                        ["id": 61, "discussion": 601, "name": "Lịch bảo vệ đồ án", "subject": "Lịch bảo vệ đồ án", "message": "<p>Tuần sau</p>", "userfullname": "Giảng viên", "numreplies": 3, "pinned": true],
                    ],
                ])

            case "core_message_send_messages_to_conversation":
                return jsonResponse([
                    ["id": 8001, "useridfrom": 9001, "text": "Em cảm ơn thầy ạ!", "timecreated": 1797910000],
                ])

            default:
                return jsonResponse([:])
            }
        }

        let draftID = try await endpoints.uploadDraftFile(
            data: Data("%PDF-1.4".utf8),
            fileName: "report.pdf",
            mimeType: "application/pdf"
        )
        #expect(draftID == 555777)

        try await endpoints.saveAssignmentSubmission(assignID: 502, onlineText: "<p>Nộp bài</p>", draftItemID: draftID)
        try await endpoints.submitAssignmentForGrading(assignID: 502)

        let attempt = try await endpoints.startQuizAttempt(quizID: 701)
        #expect(attempt.id == 9901)

        let pageData = try await endpoints.fetchQuizAttemptData(attemptID: attempt.id, page: 0)
        #expect(pageData.nextPage == -1)
        #expect(pageData.questions.count == 1)
        #expect(pageData.questions[0].sequenceCheckName == "q9901:1_:sequencecheck")
        #expect(pageData.questions[0].choices.count == 2)
        #expect(pageData.questions[0].choices[0].label == "A. Apple Platforms & Linux")

        let finalState = try await endpoints.processQuizAttempt(
            attemptID: attempt.id,
            answers: [("q9901:1_answer", "0"), ("q9901:1_:sequencecheck", "1")],
            finish: true
        )
        #expect(finalState == "finished")

        let discussions = try await endpoints.fetchForumDiscussions(forumID: 201)
        #expect(discussions.count == 1)
        #expect(discussions[0].isPinned == true)

        let sent = try await endpoints.sendConversationMessage(conversationID: 401, text: "Em cảm ơn thầy ạ!")
        #expect(sent?.id == 8001)
    }

    @Test func encodesAndDecodesLMSSessionCredentialsAndStripsHTMLCleanly() throws {
        let original = LMSSessionCredentials(
            wsToken: "abcdef0123456789",
            cookieHeader: "MoodleSession=xyz",
            sesskey: "k123",
            userID: 42
        )
        let encoded = original.encodedHeaderPayload()
        let decoded = try #require(LMSSessionCredentials.decode(from: encoded))
        #expect(decoded == original)

        let course = LMSCourse(
            id: 9,
            shortName: "2627HK2_010151100999",
            fullName: "[010151100999] - Kiến trúc máy tính - 26IT201; 26IT202 (HK2-2627)"
        )
        #expect(course.cleanTitle == "Kiến trúc máy tính")
        #expect(course.courseCode == "010151100999")
        #expect(course.semesterTag == "HK2 26-27")

        let plain = LMSHTMLFormatter.plainText(from: "<p>Bài 1 &amp; Bài 2<br/>Điểm &ge; 5.0</p>")
        #expect(plain.contains("Bài 1 & Bài 2"))
    }

    @Test func separatesLateSubmissionsFromEarlyOrOnTimeAndBuildsCustomDeadlineReminders() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let earlyDue = now.addingTimeInterval(-3600)
        let earlySubmitted = earlyDue.addingTimeInterval(-7200) // 2h early

        let lateDue = now.addingTimeInterval(-7200)
        let lateSubmitted = lateDue.addingTimeInterval(900) // 15m late

        let upcomingDue = now.addingTimeInterval(4 * 86_400) // 4 days ahead

        let fileURL = try #require(URL(string: "https://lms.vau.edu.vn/webservice/pluginfile.php/1/assign/1/homework.docx"))
        let submittedFile = LMSFileItem(fileName: "homework.docx", mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document", fileSize: 1024, fileURL: fileURL)

        let earlyAssign = LMSAssignment(
            id: 1, cmid: 11, courseID: 101, courseName: "Lập trình cơ bản",
            name: "Lab 1", dueDate: earlyDue, submissionStatus: .submitted,
            submittedAt: earlySubmitted, submittedFiles: [submittedFile]
        )
        let lateAssign = LMSAssignment(
            id: 2, cmid: 12, courseID: 101, courseName: "Lập trình cơ bản",
            name: "Lab 2", dueDate: lateDue, submissionStatus: .submitted,
            submittedAt: lateSubmitted, submittedFiles: [submittedFile]
        )
        let openAssign = LMSAssignment(
            id: 3, cmid: 13, courseID: 101, courseName: "Lập trình cơ bản",
            name: "Lab 3", dueDate: upcomingDue, submissionStatus: .notSubmitted,
            canEdit: true, canSubmit: true
        )

        #expect(earlyAssign.isSubmittedOnTimeOrEarly)
        #expect(!earlyAssign.isSubmittedLate)
        #expect(earlyAssign.category(at: now) == .submittedOnTime)
        #expect(earlyAssign.submissionTimingText(language: .vi) == "Nộp sớm 2 giờ")

        #expect(lateAssign.isSubmittedLate)
        #expect(!lateAssign.isSubmittedOnTimeOrEarly)
        #expect(lateAssign.category(at: now) == .submittedLate)
        #expect(lateAssign.submissionTimingText(language: .vi) == "Nộp trễ 15 phút")

        let forumWithDue = LMSForum(
            id: 55, cmid: 555, courseID: 101, name: "Thảo luận tuần 4",
            dueDate: now.addingTimeInterval(2 * 86_400)
        )
        let hk2Course = LMSCourse(
            id: 101, shortName: "2627HK2_010151100416",
            fullName: "[010151100416] - Lập trình cơ bản (HK2-2627)",
            assignmentTotal: 3, assignmentSubmitted: 2, assignmentSubmittedLate: 1
        )
        let hk1Course = LMSCourse(
            id: 102, shortName: "2627HK1_010110000103",
            fullName: "[010110000103] - Triết học Mác - Lênin (HK1-2627)"
        )

        let overview = LMSDashboardOverview(
            courses: [hk2Course, hk1Course],
            assignments: [earlyAssign, lateAssign, openAssign],
            forums: [forumWithDue]
        )

        #expect(overview.currentSemesterTag == "HK2 26-27")
        #expect(overview.courses(inSemester: "HK2 26-27").map(\.id) == [101])
        #expect(overview.courses(inSemester: "HK1 26-27").map(\.id) == [102])
        #expect(overview.courses(inSemester: nil).count == 2)

        let summary = overview.makeProgressSummary(now: now)
        #expect(summary.submittedOnTimeCount == 1)
        #expect(summary.submittedLateCount == 1)
        #expect(summary.submittedFilesCount == 2)
        #expect(summary.pendingTasks == 1)
        #expect(summary.upcomingDeadlines.count == 2) // forum (2d) then openAssign (4d)
        #expect(summary.upcomingDeadlines.first?.id == "forum-55")

        // Presets (30m, 60m, 1d, 2d, 3d) + custom offset (90m) + exact custom date
        var cfg = LMSDeadlineReminderConfig()
        for preset in LMSReminderPreset.allCases {
            cfg.toggleLeadMinutes(preset.minutes)
        }
        cfg.addLeadMinutes(90) // custom 1h30m before due
        let exactCustom = now.addingTimeInterval(3600 * 12)
        cfg.addCustomFireDate(exactCustom)

        let built = LocalLMSDeadlineReminder.buildReminders(
            deadlines: overview.allDeadlines(now: now),
            configs: [
                openAssign.deadlineID: cfg,
                earlyAssign.deadlineID: cfg, // completed assignment must be skipped!
            ],
            now: now
        )
        #expect(built.count == 7) // 5 presets + 1 custom lead + 1 exact date
        #expect(built.allSatisfy { $0.deadlineID == openAssign.deadlineID })
        #expect(built.allSatisfy { $0.triggerDate > now })
        #expect(built.first?.triggerDate == exactCustom)

        // Global automatic reminder rule across multiple assignments (user scenario):
        // BT1 due 20/07/2027 16:30, BT2 due 23/07/2027 14:30, global lead = 1 day (1440 min)
        // -> fires at 19/07/2027 16:30 and 22/07/2027 14:30; attendance events are excluded!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        let refNow = try #require(cal.date(from: DateComponents(year: 2027, month: 7, day: 1, hour: 9, minute: 0)))
        let due1 = try #require(cal.date(from: DateComponents(year: 2027, month: 7, day: 20, hour: 16, minute: 30)))
        let due2 = try #require(cal.date(from: DateComponents(year: 2027, month: 7, day: 23, hour: 14, minute: 30)))
        let expectFire1 = try #require(cal.date(from: DateComponents(year: 2027, month: 7, day: 19, hour: 16, minute: 30)))
        let expectFire2 = try #require(cal.date(from: DateComponents(year: 2027, month: 7, day: 22, hour: 14, minute: 30)))

        let bt1 = LMSDeadlineItem(id: "assign-10", kind: .assignment, courseName: "Kiến trúc máy tính", title: "Bài tập 1", dueDate: due1)
        let bt2 = LMSDeadlineItem(id: "assign-11", kind: .assignment, courseName: "Lập trình cơ bản", title: "Bài tập 2", dueDate: due2)
        let att = LMSDeadlineItem(id: "event-99", kind: .attendance, courseName: "Kiến trúc máy tính", title: "Điểm danh", dueDate: due1)

        let globalAlerts = LocalLMSDeadlineReminder.buildGlobalReminders(
            deadlines: [bt1, bt2, att],
            enabled: true,
            leadMinutesList: [1440],
            now: refNow
        )
        #expect(globalAlerts.count == 2)
        #expect(globalAlerts[0].deadlineID == "assign-10")
        #expect(globalAlerts[0].triggerDate == expectFire1)
        #expect(globalAlerts[1].deadlineID == "assign-11")
        #expect(globalAlerts[1].triggerDate == expectFire2)

        let disabledAlerts = LocalLMSDeadlineReminder.buildGlobalReminders(
            deadlines: [bt1, bt2],
            enabled: false,
            leadMinutesList: [1440],
            now: refNow
        )
        #expect(disabledAlerts.isEmpty)
    }

    @Test func buildsOpenTimeRemindersAndDetectsNewlyPostedActivitiesWithoutFirstSyncSpam() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let course = LMSCourse(id: 7, shortName: "511004", fullName: "Lập trình cơ bản - HK2 26-27")

        let existingOpen = LMSAssignment(
            id: 100, cmid: 1000, courseID: 7, courseName: "Lập trình cơ bản",
            name: "Bài tập 1",
            dueDate: now.addingTimeInterval(86_400),
            allowSubmissionsFromDate: now.addingTimeInterval(-3600),
            submissionStatus: .notSubmitted
        )
        let lockedFuture = LMSAssignment(
            id: 101, cmid: 1001, courseID: 7, courseName: "Lập trình cơ bản",
            name: "Bài tập 2 (Chưa mở)",
            dueDate: now.addingTimeInterval(172_800),
            allowSubmissionsFromDate: now.addingTimeInterval(7200),
            submissionStatus: .notSubmitted
        )
        let lockedQuiz = LMSQuiz(
            id: 201, cmid: 2001, courseID: 7, courseName: "Lập trình cơ bản",
            name: "Quiz Chương 3",
            timeOpen: now.addingTimeInterval(3600),
            timeClose: now.addingTimeInterval(86_400),
            canAttempt: false
        )

        let firstOverview = LMSDashboardOverview(
            siteInfo: LMSSiteInfo(userID: 42),
            courses: [course],
            assignments: [existingOpen, lockedFuture],
            quizzes: [lockedQuiz],
            fetchedAt: now
        )

        // Open-time reminders schedule exact open timestamps for unopened tasks only.
        let openAlerts = firstOverview.buildOpenTimeReminders(enabled: true, now: now)
        #expect(openAlerts.count == 2)
        #expect(openAlerts[0].eventKind == .opened)
        #expect(openAlerts[0].kind == .quiz)
        #expect(openAlerts[0].triggerDate == now.addingTimeInterval(3600))
        #expect(openAlerts[1].eventKind == .opened)
        #expect(openAlerts[1].kind == .assignment)
        #expect(openAlerts[1].triggerDate == now.addingTimeInterval(7200))

        // First-ever sync (previousKnownIDs == nil) seeds silently with 0 immediate alerts.
        let (firstAlerts, seededIDs) = firstOverview.detectNewActivityAlerts(
            previousKnownIDs: nil,
            enabled: true,
            now: now
        )
        #expect(firstAlerts.isEmpty)
        #expect(seededIDs == Set(["assign-100", "assign-101", "quiz-201"]))

        // Second sync discovers a brand-new assignment and fires 1 immediate `.newlyPosted` alert.
        let newlyPosted = LMSAssignment(
            id: 102, cmid: 1002, courseID: 7, courseName: "Lập trình cơ bản",
            name: "Bài tập 3 (Mới đăng)",
            dueDate: now.addingTimeInterval(43_200),
            allowSubmissionsFromDate: now.addingTimeInterval(-60),
            submissionStatus: .notSubmitted
        )
        let secondOverview = LMSDashboardOverview(
            siteInfo: LMSSiteInfo(userID: 42),
            courses: [course],
            assignments: [existingOpen, lockedFuture, newlyPosted],
            quizzes: [lockedQuiz],
            fetchedAt: now.addingTimeInterval(300)
        )
        let (newAlerts, updatedIDs) = secondOverview.detectNewActivityAlerts(
            previousKnownIDs: seededIDs,
            enabled: true,
            now: now
        )
        #expect(newAlerts.count == 1)
        #expect(newAlerts[0].eventKind == .newlyPosted)
        #expect(newAlerts[0].title == "Bài tập 3 (Mới đăng)")
        #expect(updatedIDs.contains("assign-102"))

        // Third sync with the same data produces 0 duplicate alerts.
        let (repeatAlerts, _) = secondOverview.detectNewActivityAlerts(
            previousKnownIDs: updatedIDs,
            enabled: true,
            now: now
        )
        #expect(repeatAlerts.isEmpty)
    }
}
