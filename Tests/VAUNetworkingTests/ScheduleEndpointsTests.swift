import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("ScheduleEndpoints")
struct ScheduleEndpointsTests {
    @Test func sendsExactWeeklySemesterAndNoParamExamRequestsAndMerges() async throws {
        let (authed, mock) = try makeAuthenticatedMock()
        let endpoints = ScheduleEndpoints(client: authed)

        await mock.enqueueJSON("""
        {
          "data": [
            {
              "id": "lesson-1",
              "courseSectionCode": "010100420101",
              "subjectName": "Kien truc hang khong",
              "roomCode": "P. A303",
              "studyDate": "2026-12-22",
              "periodFrom": 1,
              "periodTo": 3,
              "periodStartTime": "07:00:00",
              "periodEndTime": "09:40:00"
            }
          ]
        }
        """)

        let targetDate = try #require(FlexibleDateParser.parse("2026-12-22"))
        let weekly = try await endpoints.fetchWeeklySchedule(date: targetDate, isMonthly: false, language: .en)
        #expect(weekly.count == 1)
        #expect(weekly[0].normalizedRoom?.canonicalCode == "A303")
        #expect(weekly[0].startTimeText == "07:00")

        await mock.enqueueJSON("""
        {
          "data": [
            {
              "date": "2026-12-22",
              "events": [
                {
                  "id": "exam-1",
                  "title": "Thi cuoi ky iOS",
                  "courseSectionCode": "010100420502",
                  "location": "F100",
                  "start": "2026-12-22T13:30:00+07:00",
                  "end": "2026-12-22T15:00:00+07:00",
                  "examFormatTitle": "Tu luan",
                  "seatNumber": "042",
                  "durationMinutes": 90
                }
              ]
            }
          ]
        }
        """)

        let exams = try await endpoints.fetchExamSchedule()
        #expect(exams.count == 1)
        #expect(exams[0].kind.isExam)
        #expect(exams[0].normalizedRoom?.buildingID == "toaH")
        #expect(exams[0].normalizedRoom?.floorIndex == 0)
        // Hour fallback: 13:30 -> period 7, 15:00 - 1min (14:59) -> period 8.
        #expect(exams[0].startPeriod == 7)
        #expect(exams[0].endPeriod == 8)

        let merged = ScheduleEndpoints.mergeSchedule(lessons: weekly, exams: exams)
        #expect(merged.map(\.id) == ["lesson-1", "exam-1"])

        let recorded = await mock.requests()
        #expect(recorded[0].url.query?.contains("date=2026-12-22") == true)
        #expect(recorded[0].url.query?.contains("viewMode=weekly") == true)
        #expect(recorded[0].url.query?.contains("scheduleType=0") == true)
        #expect(recorded[0].url.query?.contains("isEnglish=true") == true)
        // Exam schedule endpoint MUST NOT pass any query parameters.
        #expect(recorded[1].url.path == "/api/v1/mobile/exam/schedule/by-day")
        #expect(recorded[1].url.query == nil)
    }

    private func makeAuthenticatedMock() throws -> (AuthenticatedHTTPClient, MockHTTPTransport) {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "valid-token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        return (AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator), mock)
    }
}
