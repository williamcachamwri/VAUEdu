import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("TrainingDaysEndpoints")
struct TrainingDaysEndpointsTests {
    @Test func decodesLiveTrainingDaysOverviewEventsSessionsAndMutations() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, _ in "ngay_ren_luyen_session=mock-cookie" }
        )

        await mock.setHandler { req in
            switch (req.method, req.url.path) {
            case (.get, "/api/academic-terms"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "terms": [
                        { "id": "term-1", "yearRange": "2026-2027", "semester": "SEMESTER_1" }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/events"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "events": [
                        {
                          "id": "ev-1",
                          "title": "Blood Donation Day",
                          "imageUrl": "/uploads/events/media/banner.png",
                          "description": "Community event<div><br></div><div>Bring ID</div>",
                          "location": "Hall F100",
                          "registrationOpenAt": "2026-12-19T13:00:00.000Z",
                          "registrationCloseAt": "2026-12-24T13:00:00.000Z",
                          "startAt": "2026-12-24T23:30:00.000Z",
                          "endAt": "2026-12-26T06:00:00.000Z",
                          "status": "OPEN",
                          "capacity": 1100,
                          "pointsPerAttendance": 1,
                          "requiresCheckout": true,
                          "oneSessionPerStudent": false,
                          "registrationCount": 996,
                          "isFull": false,
                          "academicTerm": { "yearRange": "2026-2027", "semester": "SEMESTER_1" }
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/my/training-days"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "importedPoints": 1.5,
                      "importedSources": [
                        { "id": "imp-1", "title": "Youth Union", "points": 1.5 }
                      ],
                      "pointsFromEvents": 2.0,
                      "totalPoints": 3.5,
                      "participations": [
                        {
                          "id": "p-1",
                          "points": 2.0,
                          "checkinAt": "2026-11-10T08:00:00.000Z",
                          "event": { "title": "Aviation Summit", "location": "Hall F100" }
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/my/registrations"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "summary": { "total": 1, "checkedIn": 1, "notCheckedIn": 0 },
                      "registrations": [
                        {
                          "id": "reg-1",
                          "registeredSessionIds": ["sess-1"],
                          "attendances": [
                            { "sessionId": "sess-1", "checkinAt": "2026-12-24T23:45:00.000Z", "checkoutAt": null }
                          ],
                          "event": {
                            "id": "ev-1",
                            "title": "Blood Donation Day",
                            "pointsPerAttendance": 1,
                            "requiresCheckout": true,
                            "status": "OPEN"
                          }
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/events/ev-1"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "event": {
                        "id": "ev-1",
                        "title": "Blood Donation Day",
                        "pointsPerAttendance": 1,
                        "requiresCheckout": true,
                        "oneSessionPerStudent": true,
                        "canRegister": true,
                        "displayStatus": "registration_open",
                        "sessions": [
                          {
                            "id": "sess-1",
                            "sessionSlot": 1,
                            "date": "2026-12-24T17:00:00.000Z",
                            "startTime": "2026-12-24T23:30:00.000Z",
                            "endTime": "2026-12-25T04:00:00.000Z",
                            "capacity": 600,
                            "registrationCount": 599
                          }
                        ]
                      },
                      "myRegistration": {
                        "id": "reg-1",
                        "registeredSessionIds": ["sess-1"],
                        "attendances": []
                      }
                    }
                    """.utf8)
                )
            case (.post, "/api/events/ev-1/register"):
                let obj = try #require(try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any])
                #expect(obj["sessionIds"] as? [String] == ["sess-1"])
                return HTTPResponse(statusCode: 200, body: Data("{}".utf8))
            case (.patch, "/api/events/ev-1/register"):
                return HTTPResponse(statusCode: 200, body: Data("{}".utf8))
            case (.delete, "/api/events/ev-1/register"):
                return HTTPResponse(statusCode: 200, body: Data("{}".utf8))
            case (.get, "/api/events/ev-1/my-qr"):
                return HTTPResponse(statusCode: 200, body: Data(#"{"username":"2254810128"}"#.utf8))
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let overview = try await endpoints.fetchTrainingDaysOverview()
        #expect(overview.totalDays == 3.5)
        #expect(overview.pointsFromEvents == 2.0)
        #expect(overview.importedPoints == 1.5)
        #expect(overview.importedSources.count == 1)
        #expect(overview.records.count == 1)
        #expect(overview.checkedInCount == 1)
        #expect(overview.events.count == 1)
        #expect(overview.events[0].trainingDays == 1)
        #expect(overview.events[0].registeredCount == 996)
        #expect(overview.events[0].requiresCheckout == true)
        #expect(overview.events[0].isRegistered == true)
        #expect(overview.events[0].imageURL?.absoluteString == "https://nrl.vau.edu.vn/uploads/events/media/banner.png")

        let detail = try await endpoints.fetchTrainingEventDetail(id: "ev-1")
        #expect(detail.sessions.count == 1)
        #expect(detail.oneSessionPerStudent == true)
        #expect(detail.myRegistration?.registeredSessionIDs == ["sess-1"])

        try await endpoints.registerForTrainingEvent(id: "ev-1", sessionIDs: ["sess-1"])
        try await endpoints.updateTrainingEventRegistration(id: "ev-1", sessionIDs: ["sess-1"])
        try await endpoints.cancelTrainingEventRegistration(id: "ev-1")
        let qr = try await endpoints.fetchTrainingEventCheckInQR(id: "ev-1")
        #expect(qr == "2254810128")
    }
}
