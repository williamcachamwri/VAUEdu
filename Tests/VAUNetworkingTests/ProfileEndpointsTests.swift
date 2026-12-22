import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("ProfileEndpoints")
struct ProfileEndpointsTests {
    @Test func fetchesSummaryFullProfileAvatarAndConfirmationStatus() async throws {
        let (authed, mock) = try makeAuthenticatedMock()
        let endpoints = ProfileEndpoints(client: authed)

        await mock.enqueueJSON("""
        {
          "statusCode": 200,
          "success": true,
          "data": {
            "studentCode": "2254810128",
            "studentName": "Nguyen Minh Khang",
            "className": "22DHTH01",
            "major": "Cong nghe thong tin",
            "faculty": "Khoa CNTT",
            "birthDate": "14/08/2004"
          }
        }
        """)
        let summary = try await endpoints.fetchSummaryProfile()
        #expect(summary.studentCode == "2254810128")
        #expect(summary.fullName == "Nguyen Minh Khang")
        #expect(summary.hasValidQRCode)

        await mock.enqueueJSON("""
        {
          "data": {
            "studentCode": "2254810128",
            "fullName": "Nguyen Minh Khang",
            "gender": "Nam",
            "nativePlace": "Binh Dinh",
            "identityCardNumber": "079204018291",
            "identityCardIssueDate": "12/05/2021",
            "trainingTypeName": "Chinh quy",
            "secondaryEmail": "khang@gmail.com",
            "familyRelations": [
              {"id": "f1", "relationTypeName": "Cha", "fullName": "Nguyen Van Hung", "yearOfBirth": "1974"}
            ]
          }
        }
        """)
        let full = try await endpoints.fetchFullProfile()
        #expect(full.basic.nativePlace == "Binh Dinh")
        #expect(full.identityCard.issuedDate == "12/05/2021")
        #expect(full.academic.trainingType == "Chinh quy")
        #expect(full.familyRelations.count == 1)
        #expect(full.familyRelations[0].relationType == "Cha")

        let sampleBytes = Data([0x89, 0x50, 0x4e, 0x47])
        await mock.enqueueJSON(#"{"data":{"avatar":"data:image/png;base64,\#(sampleBytes.base64EncodedString())"}}"#)
        let avatar = try await endpoints.fetchAvatarData()
        #expect(avatar == sampleBytes)

        await mock.enqueueJSON(#"{"data":{"isConfirmed":false}}"#)
        let confirmation = try await endpoints.fetchProfileConfirmationStatus()
        #expect(confirmation.isConfirmed == false)
        #expect(confirmation.confirmationURL == AppEnvironment.production.personalProfileWebURL)

        await mock.enqueueJSON(#"{"success":true,"data":null}"#)
        let missingAvatar = try await endpoints.fetchAvatarData()
        #expect(missingAvatar == nil)

        // Binary JPEG response even without image/* Content-Type.
        let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        await mock.enqueue(
            HTTPResponse(
                statusCode: 200,
                headers: ["Content-Type": "application/octet-stream"],
                body: jpegBytes
            )
        )
        let binaryAvatar = try await endpoints.fetchAvatarData()
        #expect(binaryAvatar == jpegBytes)

        // Remote image URL returned inside JSON envelope.
        await mock.enqueueJSON(#"{"success":true,"data":{"avatarUrl":"/Media/avatars/2254810128.jpg"}}"#)
        await mock.enqueue(
            HTTPResponse(
                statusCode: 200,
                headers: ["Content-Type": "image/jpeg"],
                body: jpegBytes
            )
        )
        let urlAvatar = try await endpoints.fetchAvatarData()
        #expect(urlAvatar == jpegBytes)

        let requests = await mock.requests()
        #expect(requests.count == 8)
        #expect(requests[0].url.host == "portal.vau.edu.vn")
        #expect(requests[0].url.path == "/api/user/get-summary-profile")
        #expect(requests[1].url.path == "/api/user/profile")
        #expect(requests[2].url.path == "/api/user/image")
        #expect(requests[3].url.path == "/api/personal-profile/me")
        #expect(requests[4].url.path == "/api/user/image")
        #expect(requests[5].url.path == "/api/user/image")
        #expect(requests[6].url.path == "/api/user/image")
        #expect(requests[7].url.host == "media.vaa.edu.vn")
        #expect(requests[7].url.path == "/Media/avatars/2254810128.jpg")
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
