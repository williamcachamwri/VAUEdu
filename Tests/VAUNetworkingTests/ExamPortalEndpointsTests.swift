import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("ExamPortalEndpoints")
struct ExamPortalEndpointsTests {
    @Test func loadsOverviewBooksSlotsAndManagesReviewRequestsWithBearerRefresh() async throws {
        let mock = MockHTTPTransport()
        actor Counter {
            var refreshes = 0
            func bump() { refreshes += 1 }
        }
        let counter = Counter()

        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { scope, forceRefresh in
                #expect(scope == .examPortal)
                if forceRefresh {
                    await counter.bump()
                    return "Bearer fresh-exam-jwt"
                }
                return "Bearer stale-exam-jwt"
            }
        )

        await mock.setHandler { req in
            if req.headers["Authorization"] == "Bearer stale-exam-jwt" {
                return HTTPResponse(statusCode: 401, body: Data(#"{"message":"Unauthorized"}"#.utf8))
            }
            #expect(req.headers["Authorization"] == "Bearer fresh-exam-jwt")

            switch (req.method, req.url.path) {
            case (.get, "/api/v1/students/me/exam-registrations"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "statusCode": 200,
                      "data": [
                        {
                          "examRegistrationId": "reg-1",
                          "examPeriodId": "ep-1",
                          "examPeriodName": "Thi giữa kỳ lần 2",
                          "courseSectionId": "cs-1",
                          "courseSectionCode": "010110006011",
                          "courseSectionName": "Tổng quan hàng không dân dụng",
                          "examDate": "2026-11-16",
                          "examStartTime": "18:30:00",
                          "examEndTime": "19:00:00",
                          "examDurationMinutes": 30,
                          "examFormat": "MCQ_ONLINE",
                          "examFormatTitle": "Trắc nghiệm trên máy tính",
                          "roomName": "G506",
                          "computerName": "PC50",
                          "canExam": 1
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/v1/students/me/exam-registrations/non-online-mcq"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[]}"#.utf8))
            case (.get, "/api/v1/students/me/available-exam-periods"):
                if req.url.query?.contains("groupBy=courseSection") == true {
                    return HTTPResponse(
                        statusCode: 200,
                        body: Data("""
                        {
                          "data": [
                            {
                              "courseSectionId": "cs-1",
                              "courseSectionCode": "010110006011",
                              "courseSectionName": "Tổng quan hàng không dân dụng",
                              "subjectName": "Tổng quan hàng không dân dụng",
                              "academicYearName": "2026 - 2027",
                              "semesterName": "HK 1",
                              "periodCount": 2,
                              "hasOpenRegistration": 1
                            }
                          ]
                        }
                        """.utf8)
                    )
                }
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "courseSectionId": "cs-1",
                          "courseSectionCode": "010110006011",
                          "courseSectionName": "Tổng quan hàng không dân dụng",
                          "canExam": 1,
                          "examPeriod": { "id": "ep-2", "name": "Thi cuối kỳ" },
                          "registrationInfo": { "isRegistered": 0, "canRegister": 1, "isLocked": 0 }
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/v1/exam-review-requests/reviewable-results"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "examResultId": "res-1",
                          "courseSectionCode": "010110000103",
                          "courseSectionName": "Triết học Mác - Lênin",
                          "examPeriodName": "Giữa kỳ lần 2",
                          "examDate": "2026-11-12",
                          "examSessionName": "Ca 6",
                          "originalScore": 5.6,
                          "finalScore": 5.6,
                          "alreadyRequested": 0,
                          "examReviewPeriodId": "rev-period-1"
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/v1/exam-review-requests/my"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[]}"#.utf8))
            case (.get, "/api/v1/academic-years"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[{"id":"ay-1","name":"2026 - 2027"}]}"#.utf8))
            case (.get, "/api/v1/semesters"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[{"id":"sem-1","name":"HK 1","academicYearId":"ay-1"}]}"#.utf8))
            case (.get, "/api/v1/students/me/exam-dates"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "examDate": "2026-12-28",
                          "timeSlots": [
                            {
                              "examRegistrationSlotId": "slot-1",
                              "startTime": "08:00:00",
                              "endTime": "09:00:00",
                              "remainingCapacity": 14,
                              "roomName": "G506"
                            }
                          ]
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.post, "/api/v1/students/me/exam-registrations"):
                let obj = try #require(try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any])
                #expect(obj["examRegistrationSlotId"] as? String == "slot-1")
                return HTTPResponse(statusCode: 201, body: Data(#"{"data":{"id":"reg-new"}}"#.utf8))
            case (.post, "/api/v1/exam-review-requests"):
                let obj = try #require(try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any])
                #expect(obj["examResultId"] as? String == "res-1")
                return HTTPResponse(statusCode: 201, body: Data(#"{"data":{"id":"rev-1"}}"#.utf8))
            case (.delete, "/api/v1/exam-review-requests/rev-1"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":{}}"#.utf8))
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let overview = try await endpoints.fetchExamPortalOverview()
        #expect(overview.registrations.count == 1)
        #expect(overview.registrations[0].computerName == "PC50")
        #expect(overview.registrations[0].roomName == "G506")
        #expect(overview.courseGroups.count == 1)
        #expect(overview.courseGroups[0].hasOpenRegistration == true)
        #expect(overview.reviewableResults.count == 1)
        #expect(overview.reviewableResults[0].canSubmitReview == true)
        #expect(await counter.refreshes >= 1)

        let periods = try await endpoints.fetchExamPeriodsForCourse(courseSectionID: "cs-1")
        #expect(periods.count == 1)
        #expect(periods[0].canRegister == true)

        let dates = try await endpoints.fetchExamDatesForSlotBooking(courseSectionID: "cs-1", examPeriodID: "ep-2")
        #expect(dates.count == 1)
        #expect(dates[0].timeSlots[0].remainingCapacity == 14)

        try await endpoints.createExamRegistration(
            courseSectionID: "cs-1",
            examPeriodID: "ep-2",
            slotID: "slot-1",
            examDate: "2026-12-28",
            startTime: "08:00:00",
            endTime: "09:00:00"
        )
        try await endpoints.submitExamReviewRequest(
            examReviewPeriodID: "rev-period-1",
            examResultID: "res-1",
            reason: "Kiểm tra lại điểm bài thi"
        )
        try await endpoints.cancelExamReviewRequest(id: "rev-1")
    }
}
