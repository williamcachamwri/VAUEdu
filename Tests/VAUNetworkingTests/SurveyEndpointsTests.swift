import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("SurveyEndpoints")
struct SurveyEndpointsTests {
    @Test func decodesListDetailAndPostsDraftAndSubmitPayloads() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(
                accessToken: "live-survey-token",
                refreshToken: "refresh-token",
                expiresAt: Date().addingTimeInterval(600)
            )
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let authClient = AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator)
        let endpoints = SurveyEndpoints(client: authClient)

        await mock.enqueueJSON("""
        {
          "success": true,
          "data": [
            {
              "id": 27543,
              "formId": 6,
              "periodId": 667,
              "title": "2015_PHIẾU LẤY Ý KIẾN VỀ GIẢNG DẠY MÔN HỌC",
              "courseCode": "010151100206",
              "courseName": "Cơ sở dữ liệu",
              "scopeLabel": "ĐH_CNTT_Khảo sát môn học",
              "mandatory": true,
              "lecturerName": "Nguyễn Thị Ngọc Ẩn",
              "status": "pending",
              "endAt": "2026-12-31T00:00:00",
              "canUpdate": true,
              "isDraft": false,
              "scopeId": 27543
            }
          ]
        }
        """)

        let list = try await endpoints.fetchSurveys(status: .pending)
        #expect(list.count == 1)
        #expect(list[0].id == 27543)
        #expect(list[0].courseName == "Cơ sở dữ liệu")
        #expect(list[0].mandatory == true)
        #expect(list[0].formattedDeadline == "31/12/2026")

        await mock.enqueueJSON("""
        {
          "success": true,
          "data": {
            "meta": {
              "id": 27543,
              "title": "2015_PHIẾU LẤY Ý KIẾN VỀ GIẢNG DẠY MÔN HỌC",
              "courseName": "Cơ sở dữ liệu",
              "mandatory": true,
              "status": "pending",
              "canUpdate": true,
              "scopeId": 27543
            },
            "header": "Nhận xét trung thực",
            "footer": "Xin cảm ơn!</br>Phòng Khảo thí",
            "canSubmit": true,
            "sections": [
              {
                "id": 25,
                "title": "1. NỘI DUNG",
                "sortOrder": 1,
                "questions": [
                  {
                    "id": 98,
                    "text": "1. Bám sát mục tiêu môn học",
                    "sortOrder": 1,
                    "isOpenText": false,
                    "options": [
                      { "id": 351, "text": "A. Hoàn toàn không đồng ý", "sortOrder": 1 },
                      { "id": 352, "text": "B. Không đồng ý", "sortOrder": 2 },
                      { "id": 353, "text": "C. Đồng ý", "sortOrder": 3 },
                      { "id": 354, "text": "D. Hoàn toàn đồng ý", "sortOrder": 4 }
                    ],
                    "selectedAnswerId": null,
                    "comment": null
                  }
                ]
              },
              {
                "id": 30,
                "title": "* Các ý kiến khác",
                "sortOrder": 2,
                "questions": [
                  {
                    "id": 99,
                    "text": "Ý kiến khác",
                    "sortOrder": 1,
                    "isOpenText": true,
                    "options": [],
                    "selectedAnswerId": null,
                    "comment": null
                  }
                ]
              }
            ]
          }
        }
        """)

        let detail = try await endpoints.fetchSurveyDetail(id: 27543, scopeID: 27543)
        #expect(detail.sections.count == 2)
        #expect(detail.choiceQuestions.count == 1)
        #expect(detail.openTextQuestions.count == 1)
        #expect(detail.plainFooter == "Xin cảm ơn!\nPhòng Khảo thí")

        let autoFilled = SurveyAutoFiller.autoFill(detail: detail)
        #expect(autoFilled.answers[98] == 354)
        #expect(autoFilled.comments[99] == "Không có")

        let payload = SurveyAutoFiller.buildPayload(
            for: detail,
            selectedAnswers: autoFilled.answers,
            comments: autoFilled.comments
        )
        #expect(payload.count == 2)
        #expect(payload[0] == SurveyAnswerInput(questionId: 98, answerId: 354, comment: nil))
        #expect(payload[1] == SurveyAnswerInput(questionId: 99, answerId: nil, comment: "Không có"))

        await mock.enqueueJSON(#"{"success":true,"data":null}"#)
        try await endpoints.saveDraft(id: 27543, scopeID: 27543, answers: payload)

        await mock.enqueueJSON(#"{"success":true,"data":null}"#)
        try await endpoints.submitSurvey(id: -55, scopeID: 12, answers: payload)

        let requests = await mock.requests()
        #expect(requests.count == 4)
        #expect(requests[0].url.path == "/api/surveys/me")
        #expect(requests[0].url.query == "status=pending")
        #expect(requests[1].url.path == "/api/surveys/me/27543")
        #expect(requests[2].url.path == "/api/surveys/me/27543/draft")
        #expect(requests[3].url.path == "/api/surveys/me/campaigns/55/submit")
        #expect(requests[3].url.query == "scopeId=12")
    }
}
