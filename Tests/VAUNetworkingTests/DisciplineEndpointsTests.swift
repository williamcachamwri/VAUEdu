import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("DisciplineEndpoints")
struct DisciplineEndpointsTests {
    @Test func decodesResultsSubmissionDetailTasksAppealsAndRetriesOn401() async throws {
        let mock = MockHTTPTransport()
        actor Counter {
            var refreshCount = 0
            func bump() { refreshCount += 1 }
        }
        let counter = Counter()

        let endpoints = DisciplineEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { forceRefresh in
                if forceRefresh {
                    await counter.bump()
                    return "accessToken=fresh-portal-web-jwt"
                }
                return "accessToken=stale-portal-web-jwt"
            }
        )

        await mock.setHandler { req in
            if req.headers["Cookie"] == "accessToken=stale-portal-web-jwt" {
                return HTTPResponse(statusCode: 401, body: Data(#"{"code":"AUTH_REQUIRED"}"#.utf8))
            }
            #expect(req.headers["Cookie"] == "accessToken=fresh-portal-web-jwt")

            switch (req.method, req.url.path) {
            case (.get, "/bff/sams/v1/conduct/me/results"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "submissionId": "sub-1",
                          "campaignId": "camp-1",
                          "semesterName": "HK 1 (2026-2027)",
                          "campaignName": "Đánh giá rèn luyện HK1 2026-2027",
                          "conductScore": 48,
                          "academicScore": 0,
                          "totalScore": 48,
                          "rankCode": "YEU",
                          "rankName": "Yếu",
                          "resultOrigin": "Native",
                          "canViewSubmission": true,
                          "appealWindowOpen": true,
                          "canSubmitAppeal": true,
                          "openAppealPeriods": [
                            {
                              "id": "period-1",
                              "code": "PK-2026-01",
                              "name": "Đợt phúc khảo Học kỳ I năm học 2026 - 2027",
                              "allowedAppealTypes": "Both",
                              "studentCloseAtUtc": "2026-12-27T16:59:59+00:00",
                              "maxRoundsPerStudent": 1,
                              "usedRounds": 0,
                              "canSubmitComplaint": true,
                              "canSubmitSupplement": true,
                              "requireThreeTierApproval": true
                            }
                          ]
                        }
                      ]
                    }
                    """.utf8)
                )

            case (.get, "/bff/sams/v1/conduct/submissions/sub-1"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": {
                        "submission": {
                          "id": "sub-1",
                          "campaignId": "camp-1",
                          "studentCode": "SV001",
                          "studentName": "Nguyen Van A",
                          "currentStep": 5,
                          "status": "published",
                          "totalScore": 48,
                          "finalTotalScore": 48,
                          "rankCode": "YEU",
                          "rankName": "Yếu",
                          "isOfficial": true,
                          "isPublished": true
                        },
                        "campaign": {
                          "name": "Đánh giá rèn luyện HK1 2026-2027",
                          "semesterName": "HK 1 (2026-2027)"
                        },
                        "class": {
                          "creditClassName": "26DHCNTT01"
                        },
                        "editableStep": null,
                        "canActOnCurrentStep": false,
                        "stepTotals": [
                          { "step": 1, "totalScore": 46, "rankName": "Yếu" },
                          { "step": 2, "totalScore": 41, "rankName": "Yếu" },
                          { "step": 5, "totalScore": 48, "rankName": "Yếu" }
                        ],
                        "criteria": [
                          {
                            "id": "grp-1",
                            "parentId": null,
                            "code": "I",
                            "content": "Ý thức tham gia học tập",
                            "sortOrder": 1,
                            "minScore": 0,
                            "maxScore": 20,
                            "isGroup": true
                          },
                          {
                            "id": "crit-1",
                            "parentId": "grp-1",
                            "code": "1.1",
                            "content": "Đi học đầy đủ, đúng giờ",
                            "sortOrder": 2,
                            "minScore": 0,
                            "maxScore": 5,
                            "step": 1,
                            "isGroup": false,
                            "isLockedForAppeal": false
                          },
                          {
                            "id": "crit-locked",
                            "parentId": "grp-1",
                            "code": "1.2",
                            "content": "Điểm tự động đồng bộ",
                            "sortOrder": 3,
                            "minScore": 0,
                            "maxScore": 5,
                            "isGroup": false,
                            "isLockedForAppeal": true,
                            "appealLockReason": "Hệ thống tự động"
                          }
                        ],
                        "scoreLines": [
                          { "id": "l-1", "criterionId": "crit-1", "step": 1, "score": 4 },
                          { "id": "l-5", "criterionId": "crit-1", "step": 5, "score": 5 }
                        ],
                        "effectiveScores": [
                          { "criterionId": "crit-1", "score": 5 }
                        ],
                        "evidences": [
                          { "id": "ev-1", "criterionId": "crit-1", "fileAssetId": "f-1", "fileName": "bang-diem.pdf" }
                        ],
                        "appealSummary": {
                          "canSubmitAppeal": true,
                          "appealMaxRounds": 1,
                          "usedRounds": 0,
                          "openAppealPeriods": [
                            {
                              "id": "period-1",
                              "code": "PK-2026-01",
                              "name": "Đợt phúc khảo Học kỳ I",
                              "canSubmitComplaint": true,
                              "canSubmitSupplement": true
                            }
                          ]
                        }
                      }
                    }
                    """.utf8)
                )

            case (.get, "/bff/sams/v1/conduct/submissions/sub-1/pdf"):
                #expect(req.headers["Accept"] == "application/pdf")
                return HTTPResponse(statusCode: 200, body: Data("%PDF-1.7\n%%EOF".utf8))

            case (.get, "/bff/sams/v1/conduct/me/tasks"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": {
                        "requiresAction": true,
                        "blocksOtherFeatures": false,
                        "tasks": [
                          {
                            "campaignId": "camp-2",
                            "campaignName": "Tự đánh giá HK2",
                            "creditClassId": "cls-1",
                            "step": 1,
                            "status": "open"
                          }
                        ]
                      }
                    }
                    """.utf8)
                )

            case (.post, "/bff/sams/v1/files"):
                let bodyText = String(data: req.body ?? Data(), encoding: .isoLatin1) ?? ""
                #expect(bodyText.contains("name=\"module\"\r\n\r\nconduct"))
                #expect(bodyText.contains("name=\"purpose\"\r\n\r\nCONDUCT_EVIDENCE"))
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"id":"file-42","fileName":"proof.jpg","contentType":"image/jpeg","sizeBytes":128}}"#.utf8)
                )

            case (.post, "/bff/sams/v1/conduct/submissions/sub-1/appeals"):
                let bodyObj = try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any]
                #expect(bodyObj?["appealType"] as? String == "Complaint")
                #expect(bodyObj?["appealPeriodId"] as? String == "period-1")
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"id":"ap-1","code":"PK-2026-0001","submissionId":"sub-1","appealType":"Complaint","status":"PendingAdvisor","reason":"Thiếu điểm hoạt động"}}"#.utf8)
                )

            case (.get, "/bff/sams/v1/conduct/appeals/ap-1"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": {
                        "id": "ap-1",
                        "code": "PK-2026-0001",
                        "submissionId": "sub-1",
                        "appealType": "Complaint",
                        "status": "NeedsSupplement",
                        "supplementRequestNote": "Bổ sung giấy xác nhận",
                        "permissions": {
                          "canWithdraw": true,
                          "canResubmitSupplement": true
                        },
                        "items": [
                          {
                            "id": "item-1",
                            "criterionId": "crit-1",
                            "criterionCode": "1.1",
                            "criterionTitle": "Đi học đầy đủ",
                            "scoreBefore": 3,
                            "requestedScore": 5
                          }
                        ]
                      }
                    }
                    """.utf8)
                )

            case (.post, "/bff/sams/v1/conduct/appeals/ap-1/resubmit-supplement"):
                let bodyObj = try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any]
                #expect(bodyObj?["responseNote"] as? String == "Đã bổ sung minh chứng")
                #expect((bodyObj?["fileAssetIds"] as? [String]) == ["file-42"])
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"id":"ap-1","code":"PK-2026-0001","status":"PendingAdvisor","permissions":{"canWithdraw":true,"canResubmitSupplement":false}}}"#.utf8)
                )

            case (.post, "/bff/sams/v1/conduct/appeals/ap-1/withdraw"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"id":"ap-1","code":"PK-2026-0001","status":"Withdrawn","permissions":{"canWithdraw":false,"canResubmitSupplement":false}}}"#.utf8)
                )

            case (.put, "/bff/sams/v1/conduct/submissions/sub-1/draft"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"submission":{"id":"sub-1","totalScore":50,"finalTotalScore":50}}}"#.utf8)
                )

            default:
                Issue.record("Unexpected request: \(req.method) \(req.url.path)")
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let results = try await endpoints.fetchMyResults()
        #expect(results.count == 1)
        #expect(results[0].totalScore == 48)
        #expect(results[0].hasActionableAppealWindow == true)
        #expect(results[0].openAppealPeriods.first?.code == "PK-2026-01")
        #expect(await counter.refreshCount == 1)

        let detail = try await endpoints.fetchSubmissionDetail(id: "sub-1")
        #expect(detail.stepTotals.count == 3)
        #expect(detail.topLevelGroups.count == 1)
        #expect(detail.appealableCriteria.count == 1)
        #expect(detail.effectiveScore(forCriterionID: "crit-1") == 5)
        #expect(detail.evidences.first?.fileName == "bang-diem.pdf")

        let pdf = try await endpoints.fetchSubmissionPDF(id: "sub-1")
        #expect(pdf.starts(with: Data("%PDF-".utf8)))

        let tasks = try await endpoints.fetchMyTasks()
        #expect(tasks.requiresAction == true)
        #expect(tasks.tasks.first?.creditClassID == "cls-1")

        let uploaded = try await endpoints.uploadEvidenceFile(
            data: Data([0xFF, 0xD8, 0xFF]),
            fileName: "proof.jpg",
            mimeType: "image/jpeg"
        )
        #expect(uploaded.id == "file-42")

        let created = try await endpoints.submitAppeal(
            submissionID: "sub-1",
            payload: DisciplineAppealCreatePayload(
                appealType: .complaint,
                appealPeriodId: "period-1",
                reason: "Thiếu điểm hoạt động",
                items: [DisciplineAppealItemInput(criterionId: "crit-1", requestedScore: 5, studentNote: "Tham gia đủ")],
                fileAssetIds: [uploaded.id]
            )
        )
        #expect(created.code == "PK-2026-0001")

        let appealDetail = try await endpoints.fetchAppealDetail(id: "ap-1")
        #expect(appealDetail.status == "NeedsSupplement")
        #expect(appealDetail.canResubmitSupplement == true)
        #expect(appealDetail.items.first?.currentScore == 3)
        #expect(appealDetail.items.first?.criterionContent == "Đi học đầy đủ")

        let resubmitted = try await endpoints.resubmitAppealSupplement(
            id: "ap-1",
            payload: DisciplineAppealSupplementPayload(
                responseNote: "Đã bổ sung minh chứng",
                fileAssetIds: [uploaded.id]
            )
        )
        #expect(resubmitted.status == "PendingAdvisor")

        let withdrawn = try await endpoints.withdrawAppeal(id: "ap-1")
        #expect(withdrawn.status == "Withdrawn")
        #expect(withdrawn.canWithdraw == false)

        let draft = try await endpoints.saveSubmissionDraft(
            id: "sub-1",
            step: 1,
            lines: [DisciplineDraftLineInput(criterionId: "crit-1", score: 5, note: nil)]
        )
        #expect(draft.finalTotalScore == 50)
    }
}
