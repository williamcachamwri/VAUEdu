import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("CourseRegistrationEndpoints")
struct CourseRegistrationEndpointsTests {
    @Test func parsesOverviewMergesTuitionFeesAndDetectsWeeklyGridConflicts() async throws {
        let mock = MockHTTPTransport()
        let endpoints = CourseRegistrationEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _ in "auth=%7B%7D; accessToken=portal-jwt-123" }
        )

        await mock.setHandler { req in
            #expect(req.headers["Authorization"] == "Bearer portal-jwt-123")
            #expect(req.headers["Cookie"]?.contains("accessToken=portal-jwt-123") == true)

            switch (req.method, req.url.path) {
            case (.get, "/bff/v1/student/course-registration/overview"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "success": true,
                      "data": {
                        "semesterId": "50",
                        "semesterName": "HK 2 (2026-2027)",
                        "student": {
                          "studentCode": "2671540001",
                          "studentName": "Nguyễn Văn A",
                          "className": "26IT202"
                        },
                        "window": {
                          "status": "open",
                          "startsAt": "2026-12-20T08:00:00Z",
                          "endsAt": "2026-12-28T17:00:00Z",
                          "maximumCredits": 22,
                          "canSelfCancel": true
                        },
                        "accessPolicy": {
                          "effectiveWindowStatus": "open",
                          "effectiveMaximumCredits": 20,
                          "isAcademicWarningLimit": false,
                          "isRestricted": false
                        },
                        "registeredCredits": 3,
                        "courses": [
                          {
                            "courseKey": "0101511004",
                            "courseCode": "0101511004",
                            "subjectCode": "511004",
                            "courseName": "Lập trình cơ bản",
                            "credits": 3,
                            "isRequired": true,
                            "inStudentCurriculum": true,
                            "isRegistered": true,
                            "eligibleRegistrationType": "new",
                            "enrollableClassCount": 2,
                            "prerequisites": { "isKnown": true, "unmetRequirements": [] }
                          },
                          {
                            "courseKey": "0101511003",
                            "courseCode": "0101511003",
                            "subjectCode": "511003",
                            "courseName": "Kiến trúc máy tính",
                            "credits": 2,
                            "isRequired": true,
                            "inStudentCurriculum": true,
                            "isRegistered": false,
                            "eligibleRegistrationType": "new",
                            "enrollableClassCount": 1,
                            "prerequisites": {
                              "isKnown": true,
                              "unmetRequirements": [
                                { "kind": "prerequisite", "courseCode": "511001", "courseName": "Nhập môn CNTT" }
                              ]
                            }
                          }
                        ],
                        "availableClasses": [],
                        "activeEnrollments": [
                          {
                            "enrollmentId": "enr-1",
                            "version": 2,
                            "courseClassId": "cls-1",
                            "courseClassCode": "010151100416",
                            "courseClassName": "Lập trình cơ bản",
                            "subjectName": "Lập trình cơ bản",
                            "credits": 3,
                            "registrationType": "new",
                            "practiceGroup": 1,
                            "courseClassStatus": "open",
                            "canCancel": true,
                            "isPaid": false,
                            "scheduleSummary": [
                              {
                                "dayOfWeek": 4,
                                "startPeriod": 6,
                                "endPeriod": 9,
                                "sessionType": "theory",
                                "practiceGroup": null,
                                "roomName": "CHK405",
                                "lecturerName": "Hoàng Thanh Lâm",
                                "startDate": "2026-12-23",
                                "endDate": "2027-03-10",
                                "sessionCount": 11
                              }
                            ]
                          }
                        ],
                        "recentEvents": [
                          {
                            "eventId": "ev-1",
                            "action": "enroll",
                            "courseClassCode": "010151100416",
                            "registrationType": "new",
                            "practiceGroup": 1,
                            "source": "student",
                            "occurredAt": "2026-12-24T09:00:00Z"
                          }
                        ]
                      }
                    }
                    """.utf8)
                )

            case (.get, "/bff/v1/student/tuition/course-registration-fees"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "success": true,
                      "data": {
                        "items": [
                          {
                            "courseClassCode": "010151100416",
                            "estimatedTuition": 2160000,
                            "isPaid": false,
                            "paymentDueDate": "2027-01-15"
                          }
                        ]
                      }
                    }
                    """.utf8)
                )

            case (.get, "/bff/v1/student/course-registration/courses/0101511003/classes"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "success": true,
                      "data": {
                        "classes": [
                          {
                            "courseClassId": "cls-2",
                            "code": "010151100307",
                            "name": "Kiến trúc máy tính",
                            "courseKey": "0101511003",
                            "subjectName": "Kiến trúc máy tính",
                            "credits": 2,
                            "maxStudents": 60,
                            "seatsRemaining": 12,
                            "canEnroll": true,
                            "scheduleSummary": [
                              {
                                "dayOfWeek": 4,
                                "startPeriod": 8,
                                "endPeriod": 10,
                                "sessionType": "theory",
                                "roomName": "CHG505",
                                "startDate": "2026-12-23",
                                "endDate": "2027-02-24",
                                "sessionCount": 7
                              }
                            ]
                          }
                        ]
                      }
                    }
                    """.utf8)
                )

            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let rawOverview = try await endpoints.fetchOverview(includeAvailableClasses: false)
        let fees = try await endpoints.fetchRegistrationTuitionFees(courseClassCodes: ["010151100416"])
        let overview = rawOverview.mergingFees(fees)

        #expect(overview.effectiveWindowStatus == .open)
        #expect(overview.effectiveMaximumCredits == 20)
        #expect(overview.courses.count == 2)
        #expect(overview.courses[1].prerequisites.hasUnmet)
        #expect(overview.totalEstimatedTuition == 2_160_000)
        #expect(overview.recentEvents.count == 1)

        // Fetch open classes and verify live Weekly Grid conflict detection on Wednesday P6-9 vs P8-10!
        let classes = try await endpoints.fetchCourseClasses(courseKey: "0101511003")
        #expect(classes.count == 1)
        let grid = CourseRegistrationOverview.buildWeeklyGridEntries(
            enrollments: overview.activeEnrollments,
            previewClass: classes[0]
        )
        let previewTile = grid.first { $0.isPreview }
        #expect(previewTile != nil)
        #expect(previewTile?.hasConflict == true)
        #expect(previewTile?.displayRoomCode == "G505")
        #expect(previewTile?.conflictsWithTitles.first?.contains("Lập trình cơ bản") == true)
    }

    @Test func sendsExactMutationPayloadsAndMaps429And503Errors() async throws {
        let mock = MockHTTPTransport()
        actor Recorded {
            var bodies: [String: Data] = [:]
            func save(_ path: String, data: Data?) {
                if let data {
                    bodies[path] = data
                }
            }
            func get(_ path: String) -> Data? { bodies[path] }
        }
        let recorded = Recorded()

        func jsonDict(for path: String) async -> [String: Any]? {
            guard let data = await recorded.get(path) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }

        let endpoints = CourseRegistrationEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _ in "accessToken=jwt-abc" }
        )

        await mock.setHandler { req in
            await recorded.save(req.url.path, data: req.body)
            switch req.url.path {
            case "/bff/v1/student/course-registration/enroll":
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"success":true,"data":{"students":[{"status":"accepted","message":"OK"}]}}"#.utf8)
                )
            case "/bff/v1/student/course-registration/enr-1/cancel",
                 "/bff/v1/student/course-registration/enr-1/transfer",
                 "/bff/v1/student/course-registration/enr-1/practice-group":
                return HTTPResponse(statusCode: 200, body: Data(#"{"success":true,"data":{}}"#.utf8))
            case "/bff/v1/student/course-registration/framework-program":
                return HTTPResponse(
                    statusCode: 429,
                    headers: ["Retry-After": "4"],
                    body: Data(#"{"status":429,"detail":"Hệ thống đang ưu tiên xử lý đăng ký học phần. Vui lòng xem lại mục này sau 4 giây."}"#.utf8)
                )
            case "/bff/v1/student/course-registration/overview":
                return HTTPResponse(
                    statusCode: 503,
                    body: Data(#"{"success":false,"error":{"code":"CourseRegistration.Unavailable"}}"#.utf8)
                )
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        _ = try await endpoints.enroll(
            semesterId: "50",
            courseClassId: "cls-1",
            registrationType: .new,
            practiceGroup: 2,
            requestId: "req-1"
        )
        try await endpoints.cancel(
            enrollmentId: "enr-1",
            semesterId: "50",
            courseClassId: "cls-1",
            expectedVersion: 3,
            reason: "Đổi lịch",
            requestId: "req-2"
        )
        try await endpoints.transfer(
            sourceEnrollmentId: "enr-1",
            semesterId: "50",
            sourceCourseClassId: "cls-1",
            targetCourseClassId: "cls-2",
            expectedVersion: 3,
            targetPracticeGroup: 1,
            reason: "Tránh trùng tiết",
            requestId: "req-3"
        )
        try await endpoints.changePracticeGroup(
            enrollmentId: "enr-1",
            semesterId: "50",
            courseClassId: "cls-1",
            expectedVersion: 4,
            targetPracticeGroup: 2,
            requestId: "req-4"
        )

        let enrollBody = await jsonDict(for: "/bff/v1/student/course-registration/enroll")
        #expect(enrollBody?["courseClassId"] as? String == "cls-1")
        #expect(enrollBody?["practiceGroup"] as? Int == 2)
        #expect(enrollBody?["registrationType"] as? String == "new")

        let transferBody = await jsonDict(for: "/bff/v1/student/course-registration/enr-1/transfer")
        #expect(transferBody?["sourceCourseClassId"] as? String == "cls-1")
        #expect(transferBody?["targetCourseClassId"] as? String == "cls-2")
        #expect(transferBody?["expectedVersion"] as? Int == 3)

        let pgBody = await jsonDict(for: "/bff/v1/student/course-registration/enr-1/practice-group")
        #expect(pgBody?["targetPracticeGroup"] as? Int == 2)

        do {
            _ = try await endpoints.fetchFrameworkProgram()
            Issue.record("Expected 429 rateLimited error")
        } catch let err as CourseRegistrationError {
            #expect(err.retryAfterSeconds == 4)
        }

        do {
            _ = try await endpoints.fetchOverview()
            Issue.record("Expected 503 unavailable error")
        } catch let err as CourseRegistrationError {
            if case .unavailable = err {
                // Expected
            } else {
                Issue.record("Expected .unavailable, got \(err)")
            }
        }
    }

    @Test func loadsFullSemesterProgressScheduleWithExamsRoomNormalizationAndOverlapCheck() async throws {
        let mock = MockHTTPTransport()
        let endpoints = CourseRegistrationEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _ in "accessToken=jwt-sem" }
        )

        await mock.setHandler { req in
            switch req.url.path {
            case "/bff/v1/academic/semesters":
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {"success":true,"data":[
                      {"id":49,"name":"HK 1 (2026-2027)","isActive":false},
                      {"id":50,"name":"HK 2 (2026-2027)","isActive":true}
                    ]}
                    """.utf8)
                )
            case "/bff/v1/academic/semester-schedule":
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {"success":true,"data":[
                      {
                        "id": 1, "isClassSchedule": true, "isTheory": true,
                        "classCode": "26IT204", "subjectCode": "0101100007",
                        "classGroupCode": "010110000708", "classGroupId": 44163,
                        "subjectName": "Pháp luật về hàng không",
                        "dayOfWeek": 2, "periodFrom": 11, "periodTo": 14,
                        "startDate": "2026-12-21T00:00:00", "endDate": "2027-01-18T00:00:00",
                        "roomCode": "CHG308", "roomName": "CHG308",
                        "lecturerName": "TH. ĐINH NHƯ Ý", "credits": 2
                      }
                    ]}
                    """.utf8)
                )
            case "/bff/v1/academic/semester-registered-course-sections":
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {"success":true,"data":[
                      {
                        "courseSectionId": 44163, "courseSectionCode": "010110000708",
                        "courseCode": "0101100007", "subjectCode": "100007",
                        "subjectName": "Pháp luật về hàng không", "credits": 2,
                        "classCode": "26IT204", "sectionType": "SCHEDULED",
                        "progressStartDate": "2026-12-21T00:00:00",
                        "progressEndDate": "2027-04-25T00:00:00",
                        "meetingCount": 7, "lecturerDisplay": "ĐINH NHƯ Ý"
                      },
                      {
                        "courseSectionId": 49000, "courseSectionCode": "010110009901",
                        "courseCode": "0101100099", "subjectCode": "100099",
                        "subjectName": "Giáo dục thể chất", "credits": 1,
                        "classCode": "26IT204", "sectionType": "PENDING",
                        "meetingCount": 0
                      }
                    ]}
                    """.utf8)
                )
            case "/bff/v1/integrations/students/by-code/2671540001/exam-schedule/by-day":
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {"statusCode":200,"data":[
                      {"date":"2027-02-15","events":[
                        {
                          "id":"vaa-exam-1","title":"Pháp luật về hàng không",
                          "start":"2027-02-15T14:30:00","end":"2027-02-15T15:15:00",
                          "location":"CHG505","courseSectionCode":"010110000708",
                          "examSessionType":"MIDTERM","examSessionStatus":"scheduled",
                          "sittingNumber":1,"subjectCredit":2
                        }
                      ]}
                    ]}
                    """.utf8)
                )
            case "/bff/v1/integrations/students/by-code/2671540001/tuition-extension":
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"hasTuitionExtension":true,"hasPaidAllTuition":false,"extendedCourseSectionCount":2}}"#.utf8)
                )
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let overview = try await endpoints.fetchSemesterProgressOverview(studentCode: "2671540001")
        #expect(overview.selectedSemester?.id == 50)
        #expect(overview.totalCredits == 3)
        #expect(overview.classBlocks.first?.displayRoomCode == "G308")
        #expect(overview.examBlocks.count == 1)
        #expect(overview.examBlocks.first?.displayRoomCode == "G505")
        #expect(overview.hasTuitionExtension == true)
        #expect(overview.hasPaidAllTuition == false)

        let groups = overview.groupedCourses()
        #expect(groups.count == 2)
        #expect(groups.first?.courseSectionCode == "010110000708")
        #expect(groups.first?.examBlocks.count == 1)
        #expect(groups.last?.sectionType == .pending)
    }
}
