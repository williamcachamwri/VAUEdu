import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("AttendanceEndpoints")
struct AttendanceEndpointsTests {
    @Test func fetchesHistoryAuditLogAndSubmitsValidatedComplaint() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let endpoints = AttendanceEndpoints(client: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator))

        await mock.enqueueJSON("""
        {
          "data": [
            {
              "id": "rec-1",
              "courseSectionCode": "010100420101",
              "subjectName": "Kien truc hang khong",
              "sessionDate": "22/12/2026",
              "status": "Late",
              "lateSeconds": 420
            },
            {
              "id": "rec-2",
              "courseSectionCode": "010100420502",
              "subjectName": "iOS nang cao",
              "sessionDate": "21/12/2026",
              "status": "Present"
            }
          ]
        }
        """)

        let history = try await endpoints.fetchStudentHistory()
        #expect(history.records.count == 2)
        #expect(history.stats.presentCount == 1)
        #expect(history.stats.lateCount == 1)

        await mock.enqueueJSON(#"{"data":[{"id":"h1","newStatus":"Late","lateSeconds":420,"actorName":"GV A"}]}"#)
        let audit = try await endpoints.fetchRecordAuditLog(recordID: "rec-1")
        #expect(audit.count == 1)

        await mock.enqueueJSON(#"{"data":{"id":"cmp-99","recordId":"rec-1","content":"Em bi ket xe","status":"pending"}}"#)
        let complaint = try await endpoints.submitComplaint(recordID: "rec-1", content: "  Em bi ket xe  ")
        #expect(complaint.id == "cmp-99")
        #expect(complaint.recordID == "rec-1")

        let requests = await mock.requests()
        #expect(requests.count == 3)
        #expect(requests.allSatisfy { $0.url.host == "portal.vau.edu.vn" })
        #expect(requests[0].url.path == "/api/attendance/students/history")
        #expect(requests[1].url.path == "/api/attendance/records/history")
        #expect(requests[1].url.query == "recordId=rec-1")
        #expect(requests[2].method == .post)
        #expect(requests[2].url.path == "/api/attendance/records/complaints")
        #expect(requests[2].url.query == "recordId=rec-1")
        let bodyText = String(data: requests[2].body ?? Data(), encoding: .utf8) ?? ""
        #expect(bodyText == #"{"content":"Em bi ket xe"}"#)

        await #expect(throws: AttendanceEndpointError.invalidComplaintContent) {
            _ = try await endpoints.submitComplaint(recordID: "rec-1", content: "   ")
        }
        await #expect(throws: AttendanceEndpointError.invalidComplaintContent) {
            _ = try await endpoints.submitComplaint(recordID: "rec-1", content: String(repeating: "a", count: 2001))
        }
    }
}
