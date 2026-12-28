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
            case (.get, "/api/v1/students/me/exam-schedule"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "courseSectionId": "cs-1",
                          "schedules": [
                            {
                              "examRegistrationId": "reg-2",
                              "examPeriodId": "ep-2",
                              "examPeriodName": "Thi cuối kỳ",
                              "courseSectionId": "cs-1",
                              "courseSectionCode": "010110006011",
                              "courseSectionName": "Tổng quan hàng không dân dụng",
                              "examDate": "2026-12-29",
                              "examStartTime": "09:00:00",
                              "examEndTime": "10:00:00",
                              "examSessionType": "FINAL",
                              "examSessionStatus": "scheduled",
                              "roomName": "E01",
                              "computerName": "PC12",
                              "canExam": 1
                            }
                          ]
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/v1/students/me/exam-results"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "examResultId": "res-1",
                          "courseSectionCode": "010110000103",
                          "subjectName": "Triết học Mác - Lênin",
                          "examPeriodName": "Giữa kỳ lần 2",
                          "semesterName": "HK 1",
                          "sessionType": "MIDTERM",
                          "registeredExamDate": "2026-11-12",
                          "score": 5.6,
                          "finalScore": 5.6,
                          "correctAnswers": 28,
                          "totalQuestions": 50
                        }
                      ]
                    }
                    """.utf8)
                )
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
                              "academicYearId": "ay-1",
                              "academicYearName": "2026 - 2027",
                              "semesterId": "sem-1",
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
                          "examPeriod": {
                            "id": "ep-2",
                            "name": "Thi cuối kỳ",
                            "sessionType": "FINAL",
                            "academicYearId": "ay-1",
                            "semesterId": "sem-1"
                          },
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
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[{"id":"ay-0","name":"2025 - 2026","yearStart":2025},{"id":"ay-1","name":"2026 - 2027","yearStart":2026}]}"#.utf8))
            case (.get, "/api/v1/semesters"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[{"id":"sem-0","name":"HK 1","academicYearId":"ay-0","academicYear":{"id":"ay-0","name":"2025 - 2026","yearStart":2025}},{"id":"sem-1","name":"HK 1","academicYearId":"ay-1","academicYear":{"id":"ay-1","name":"2026 - 2027","yearStart":2026}}]}"#.utf8))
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
                              "capacity": 40,
                              "roomName": "G506",
                              "note": "Mang theo thẻ sinh viên"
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
        #expect(overview.registrations.count == 2)
        #expect(overview.registrations.contains { $0.computerName == "PC50" && $0.roomName == "G506" })
        #expect(overview.registrations.contains { $0.id == "reg-2" && $0.examSessionType == "FINAL" })
        #expect(overview.academicYears.first?.id == "ay-1")
        #expect(overview.semesters.first?.id == "sem-1")
        #expect(overview.courseGroups.count == 1)
        #expect(overview.courseGroups[0].hasOpenRegistration == true)
        #expect(overview.availablePeriods.count == 1)
        #expect(overview.availablePeriods[0].canBookSlotNow == true)
        #expect(overview.reviewableResults.count == 1)
        #expect(overview.reviewableResults[0].canSubmitReview == true)
        #expect(overview.reviewableResults[0].correctAnswers == 28)
        #expect(overview.reviewableResults[0].totalQuestions == 50)
        #expect(await counter.refreshes >= 1)

        let periods = try await endpoints.fetchExamPeriodsForCourse(courseSectionID: "cs-1")
        #expect(periods.count == 1)
        #expect(periods[0].canBookSlotNow == true)

        let dates = try await endpoints.fetchExamDatesForSlotBooking(courseSectionID: "cs-1", examPeriodID: "ep-2")
        #expect(dates.count == 1)
        #expect(dates[0].timeSlots[0].remainingCapacity == 14)
        #expect(dates[0].timeSlots[0].totalCapacity == 40)
        #expect(dates[0].timeSlots[0].note == "Mang theo thẻ sinh viên")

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

    @Test func buildsUpcomingExamRemindersAndDetectsNewOpenRegistrations() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 8, minute: 0)))

        let upcomingReg = ExamRegistrationItem(
            id: "reg-upcoming",
            examPeriodName: "Thi cuối kỳ",
            courseSectionCode: "010151100307",
            courseSectionName: "Kiến trúc máy tính",
            examDate: "2026-12-27",
            examStartTime: "09:00:00",
            examEndTime: "10:00:00",
            examSessionStatus: "scheduled",
            roomName: "E01",
            computerName: "PC18"
        )
        let completedReg = ExamRegistrationItem(
            id: "reg-done",
            examPeriodName: "Thi giữa kỳ",
            courseSectionCode: "010110000103",
            courseSectionName: "Triết học",
            examDate: "2026-12-28",
            examStartTime: "09:00:00",
            examSessionStatus: "completed"
        )
        let futureRegWindow = ExamAvailablePeriodItem(
            courseSectionID: "cs-2",
            courseSectionCode: "010151100416",
            courseSectionName: "Lập trình cơ bản",
            examPeriodID: "ep-future",
            examPeriodName: "Đợt thi cuối kỳ HK2",
            canExam: true,
            isRegistered: false,
            canRegister: false,
            isLocked: false,
            registrationStartDate: now.addingTimeInterval(6 * 3600),
            registrationEndDate: now.addingTimeInterval(72 * 3600)
        )
        let openNowPeriod = ExamAvailablePeriodItem(
            courseSectionID: "cs-1",
            courseSectionCode: "010151100307",
            courseSectionName: "Kiến trúc máy tính",
            examPeriodID: "ep-open",
            examPeriodName: "Đợt thi giữa kỳ HK2",
            canExam: true,
            isRegistered: false,
            canRegister: true,
            isLocked: false,
            registrationEndDate: now.addingTimeInterval(48 * 3600)
        )

        let overview = ExamPortalOverview(
            registrations: [upcomingReg, completedReg],
            availablePeriods: [futureRegWindow, openNowPeriod]
        )

        let scheduled = overview.buildUpcomingExamAndRegistrationReminders(enabled: true, leadMinutes: 60, now: now)
        #expect(scheduled.count == 3) // 1 registrationOpened + 2 upcomingExam (24h + 60m)
        #expect(scheduled[0].kind == .registrationOpened)
        #expect(scheduled[0].triggerDate == now.addingTimeInterval(6 * 3600))
        #expect(scheduled[1].kind == .upcomingExam && scheduled[1].leadMinutes == 1440)
        #expect(scheduled[2].kind == .upcomingExam && scheduled[2].leadMinutes == 60)
        #expect(scheduled[2].roomName == "E01" && scheduled[2].computerName == "PC18")

        // First sync seeds open IDs silently without spamming.
        let (firstAlerts, seeded) = overview.detectNewOpenExamRegistrationAlerts(previousKnownIDs: nil, enabled: true, now: now)
        #expect(firstAlerts.isEmpty)
        #expect(seeded == Set([openNowPeriod.id]))

        // Previously empty known set -> newly opened period fires immediate alert.
        let (openedAlerts, updated) = overview.detectNewOpenExamRegistrationAlerts(previousKnownIDs: [], enabled: true, now: now)
        #expect(openedAlerts.count == 1)
        #expect(openedAlerts[0].kind == .newRegistrationOpen)
        #expect(openedAlerts[0].courseSectionName == "Kiến trúc máy tính")
        #expect(updated.contains(openNowPeriod.id))

        // Repeat sync does not re-notify.
        let (dupAlerts, _) = overview.detectNewOpenExamRegistrationAlerts(previousKnownIDs: updated, enabled: true, now: now)
        #expect(dupAlerts.isEmpty)
    }

    @Test func parsesRegistrationApprovalReceiptEligibilityStatesAndDetectsTransitions() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, _ in "Bearer jwt-token" }
        )

        await mock.setHandler { req in
            switch (req.method, req.url.path) {
            case (.get, "/api/v1/students/me/exam-registrations"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "examRegistrationId": "reg-shared",
                          "examPeriodName": "Thi cuối kỳ",
                          "courseSectionId": "cs-1",
                          "courseSectionCode": "010151100307",
                          "courseSectionName": "Kiến trúc máy tính",
                          "examDate": "2027-01-10",
                          "examStartTime": "08:00:00",
                          "examSessionType": "FINAL",
                          "examSessionStatus": "upcoming",
                          "canExam": 1
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/v1/students/me/exam-schedule"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "courseSectionId": "cs-1",
                          "schedules": [
                            {
                              "examRegistrationId": "reg-shared",
                              "examPeriodName": "Thi cuối kỳ",
                              "courseSectionId": "cs-1",
                              "courseSectionCode": "010151100307",
                              "courseSectionName": "Kiến trúc máy tính",
                              "examDate": "2027-01-10",
                              "examStartTime": "08:00:00",
                              "examSessionType": "FINAL",
                              "examSessionStatus": "upcoming",
                              "hasExamEligibilityReviewed": false,
                              "canExam": 1
                            },
                            {
                              "examRegistrationId": "reg-tuition",
                              "examPeriodName": "Thi cuối kỳ",
                              "courseSectionId": "cs-2",
                              "courseSectionCode": "010110000708",
                              "courseSectionName": "Pháp luật về hàng không",
                              "examDate": "2027-01-12",
                              "examStartTime": "09:30:00",
                              "examSessionType": "FINAL",
                              "examSessionStatus": "upcoming",
                              "hasExamEligibilityReviewed": false,
                              "canExam": 0,
                              "canExamReason": "Bạn chưa đóng học phí học kỳ này"
                            }
                          ]
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/v1/students/me/available-exam-periods"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "courseSectionId": "cs-1",
                          "courseSectionCode": "010151100307",
                          "courseSectionName": "Kiến trúc máy tính",
                          "canExam": 1,
                          "examPeriod": { "id": "ep-pending", "name": "Cuối kỳ HK2", "sessionType": "FINAL" },
                          "registrationInfo": { "isRegistered": 1, "canRegister": 1, "isLocked": 0 },
                          "myRegistration": { "id": "r-pend", "status": "pending", "examDate": "2027-01-10", "examSessionStartTime": "08:00:00" }
                        },
                        {
                          "courseSectionId": "cs-2",
                          "courseSectionCode": "010110000708",
                          "courseSectionName": "Pháp luật về hàng không",
                          "canExam": 1,
                          "examPeriod": { "id": "ep-rejected", "name": "Cuối kỳ HK2", "sessionType": "FINAL" },
                          "registrationInfo": { "isRegistered": 1, "canRegister": 1, "isLocked": 0 },
                          "myRegistration": { "id": "r-rej", "status": "rejected", "note": "Ca thi đã đầy" }
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.post, "/api/v1/students/me/exam-registrations"):
                return HTTPResponse(
                    statusCode: 201,
                    body: Data("""
                    {
                      "message": "Đăng ký thành công",
                      "data": {
                        "id": "reg-created-1",
                        "status": "pending",
                        "examDate": "2027-01-10"
                      }
                    }
                    """.utf8)
                )
            default:
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":[]}"#.utf8))
            }
        }

        let overview = try await endpoints.fetchExamPortalOverview()
        let shared = try #require(overview.registrations.first { $0.id == "reg-shared" })
        #expect(shared.hasExamEligibilityReviewed == false)
        #expect(shared.eligibilityState == .pendingReview)

        let tuitionBlocked = try #require(overview.registrations.first { $0.id == "reg-tuition" })
        #expect(tuitionBlocked.eligibilityState == .unpaidTuition(reason: "Bạn chưa đóng học phí học kỳ này"))

        let midterm = ExamRegistrationItem(
            id: "reg-mid",
            examPeriodName: "Giữa kỳ",
            courseSectionID: "cs-1",
            courseSectionCode: "010151100307",
            courseSectionName: "Kiến trúc máy tính",
            examSessionType: "MIDTERM",
            canExam: true,
            hasExamEligibilityReviewed: false
        )
        #expect(midterm.eligibilityState == .notApplicable)

        let pendingPeriod = try #require(overview.availablePeriods.first { $0.examPeriodID == "ep-pending" })
        #expect(pendingPeriod.isPendingApproval == true)
        #expect(pendingPeriod.hasActiveRegistration == true)
        #expect(pendingPeriod.canBookSlotNow == false)
        #expect(pendingPeriod.bookedRegistrationID == "r-pend")

        let rejectedPeriod = try #require(overview.availablePeriods.first { $0.examPeriodID == "ep-rejected" })
        #expect(rejectedPeriod.approvalStatus == .rejected)
        #expect(rejectedPeriod.hasActiveRegistration == false)
        #expect(rejectedPeriod.canRebookAfterRejectionOrCancellation == true)
        #expect(rejectedPeriod.canBookSlotNow == true)

        let receipt = try await endpoints.createExamRegistration(
            courseSectionID: "cs-1",
            examPeriodID: "ep-pending",
            slotID: "slot-9",
            examDate: "2027-01-10",
            startTime: "08:00:00",
            endTime: "09:00:00"
        )
        #expect(receipt.id == "reg-created-1")
        #expect(receipt.status == .pending)

        // Status transition notifications: seed first, then approve pending slot & eligibility.
        let (seedAlerts, seededMap) = overview.detectExamStatusChangeAlerts(previousStatuses: nil, enabled: true)
        #expect(seedAlerts.isEmpty)
        #expect(seededMap["reg:\(pendingPeriod.id)"] == "pending")
        #expect(seededMap["elig:reg-shared"] == "pending")

        let approvedOverview = ExamPortalOverview(
            registrations: [
                ExamRegistrationItem(
                    id: "reg-shared",
                    examPeriodName: "Thi cuối kỳ",
                    courseSectionID: "cs-1",
                    courseSectionCode: "010151100307",
                    courseSectionName: "Kiến trúc máy tính",
                    examDate: "2027-01-10",
                    examStartTime: "08:00:00",
                    examSessionStatus: "upcoming",
                    examSessionType: "FINAL",
                    roomName: "G505",
                    computerName: "PC12",
                    canExam: true,
                    hasExamEligibilityReviewed: true
                ),
            ],
            availablePeriods: [
                ExamAvailablePeriodItem(
                    courseSectionID: "cs-1",
                    courseSectionCode: "010151100307",
                    courseSectionName: "Kiến trúc máy tính",
                    examPeriodID: "ep-pending",
                    examPeriodName: "Cuối kỳ HK2",
                    sessionType: "FINAL",
                    canExam: true,
                    isRegistered: true,
                    canRegister: true,
                    bookedRoomName: "G505",
                    bookedComputerName: "PC12",
                    bookedDate: "2027-01-10",
                    bookedStatus: "approved"
                ),
            ]
        )

        let (transitionAlerts, afterMap) = approvedOverview.detectExamStatusChangeAlerts(
            previousStatuses: seededMap,
            enabled: true
        )
        #expect(transitionAlerts.contains { $0.kind == ExamPortalReminderKind.registrationApproved })
        #expect(transitionAlerts.contains { $0.kind == ExamPortalReminderKind.eligibilityApproved })

        let (repeatAlerts, _) = approvedOverview.detectExamStatusChangeAlerts(
            previousStatuses: afterMap,
            enabled: true
        )
        #expect(repeatAlerts.isEmpty)
    }
}
