import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("TuitionEndpoints")
struct TuitionEndpointsTests {
    @Test func fetchesOverviewAndSubmitsFormattedPlusSevenExtensionItems() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let endpoints = TuitionEndpoints(client: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator))

        await mock.enqueueJSON("""
        {
          "statusCode": 200,
          "success": true,
          "message": "OK",
          "data": {
            "studentCode": "2254810128",
            "externalTermId": 20261,
            "semesterId": "20261",
            "semesterName": "HK1 2026-2027",
            "hasTuitionExtension": true,
            "totalCourseSections": 1,
            "extendedCourseSectionCount": 1,
            "hasPaidAllTuition": false,
            "paidCourseSectionCount": 0,
            "courseSections": [
              {
                "courseSectionId": "sec-1",
                "courseSectionCode": "010100421201",
                "subjectCode": "IT4212",
                "subjectName": "Hoc may",
                "hasTuitionExtension": true,
                "tuitionExtensionDate": "2026-12-30T17:00:00+07:00",
                "isPaid": false
              }
            ]
          }
        }
        """)

        let overview = try await endpoints.fetchOverview(studentCode: " 2254810128 ", semesterID: 20261)
        #expect(overview.studentCode == "2254810128")
        #expect(overview.courseSections.count == 1)

        await mock.enqueueJSON("""
        {
          "statusCode": 200,
          "success": true,
          "message": "Updated",
          "data": {
            "totalItems": 1,
            "updatedCount": 1,
            "message": "Gia han thanh cong",
            "errors": []
          }
        }
        """)

        let targetDate = try #require(FlexibleDateParser.parse("2026-12-30T17:00:00+07:00"))
        let updateItem = TuitionExtensionUpdateItem(
            courseSectionCode: "010100421201",
            tuitionExtensionDate: targetDate
        )
        let result = try await endpoints.updateExtensions(studentCode: "2254810128", items: [updateItem])
        #expect(result.isSuccess)
        #expect(result.updatedCount == 1)

        let requests = await mock.requests()
        #expect(requests[0].url.host == "portal.vau.edu.vn")
        #expect(requests[0].url.path == "/bff/v1/integrations/students/by-code/2254810128/tuition-extension")
        #expect(requests[0].url.query == "semesterId=20261")
        #expect(requests[1].method == .put)
        #expect(requests[1].url.host == "portal.vau.edu.vn")
        #expect(requests[1].url.path == "/bff/v1/integrations/students/by-code/2254810128/tuition-extension")
        #expect(requests[1].url.query == nil)

        let bodyDict = try #require(
            try JSONSerialization.jsonObject(with: requests[1].body ?? Data()) as? [String: Any]
        )
        let items = try #require(bodyDict["items"] as? [[String: String]])
        #expect(items == [[
            "courseSectionCode": "010100421201",
            "tuitionExtensionDate": "2026-12-30T17:00:00+07:00",
        ]])

        await #expect(throws: TuitionEndpointError.emptyItems) {
            _ = try await endpoints.updateExtensions(studentCode: "2254810128", items: [])
        }
    }
}
