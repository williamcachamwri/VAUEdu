import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("LiveStudentRepository")
struct LiveStudentRepositoryTests {
    @Test func servesCachedSnapshotWhenNetworkFailsAndVerifiesAdmission() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "vau-live-repo-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "live-token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let authed = AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator)
        let repo = LiveStudentRepository(
            authenticatedClient: authed,
            publicClient: http,
            cacheStore: LocalCacheStore(directoryURL: tempDir)
        )

        await mock.enqueueJSON("""
        {
          "data": {
            "studentCode": "2254810128",
            "studentName": "Nguyen Minh Khang",
            "className": "22DHTH01",
            "major": "CNTT",
            "faculty": "Khoa CNTT"
          }
        }
        """)

        let fresh = try await repo.fetchSummaryProfile()
        #expect(fresh.isStale == false)
        #expect(fresh.value.studentCode == "2254810128")

        // Next call fails on transport: repository must return cached snapshot marked stale.
        await mock.enqueueError(HTTPError.transportError("Offline"))
        let fallback = try await repo.fetchSummaryProfile()
        #expect(fallback.isStale == true)
        #expect(fallback.value.studentCode == "2254810128")

        // Admission eligibility query param verification.
        await mock.enqueueJSON(#"{"data":{"isEligible":true}}"#)
        let eligible = try await repo.verifyAdmissionEligibility(encryptedStudentCode: "abc123token")
        #expect(eligible == true)

        let requests = await mock.requests()
        #expect(requests.first?.url.host == "portal.vau.edu.vn")
        #expect(requests.first?.url.path == "/api/user/get-summary-profile")
        #expect(requests.last?.url.host == "portal.vau.edu.vn")
        #expect(requests.last?.url.path == "/api/student/admission")
        #expect(requests.last?.url.query == "code=abc123token")
    }

    @Test func neverMasksSessionExpiredAuthErrorWithStaleCache() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "vau-live-auth-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = LocalCacheStore(directoryURL: tempDir)
        let cachedProfile = StudentSummaryProfile(
            studentCode: "2254810128",
            fullName: "Test Student",
            className: "22DHTH01",
            major: "Information Technology",
            faculty: "Faculty of Information Technology"
        )
        try await cache.save(cachedProfile, forKey: "profile.summary")

        // Vault has no tokens -> AuthenticatedHTTPClient throws AuthError.sessionExpired.
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let repo = LiveStudentRepository(
            authenticatedClient: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator),
            publicClient: http,
            cacheStore: cache
        )

        await #expect(throws: AuthError.sessionExpired("No active access token")) {
            _ = try await repo.fetchSummaryProfile()
        }
    }

    @Test func admissionEligibilityHandles409Conflict404AndPopulatedProfilePayload() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "live-token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let authed = AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator)
        let endpoints = AdmissionEndpoints(client: authed)

        // 409 Admission.ProfileCodeConflict -> ineligible (false), not thrown error.
        await mock.enqueueJSON(
            #"{"success":false,"message":"Mã hồ sơ tuyển sinh không thuộc mẫu TT26%D%.","data":null,"error":{"code":"Admission.ProfileCodeConflict"}}"#,
            statusCode: 409
        )
        #expect(try await endpoints.verifyEligibility(encryptedStudentCode: "enc1") == false)

        // 404 Admission.StudentNotFound -> ineligible (false).
        await mock.enqueueJSON(
            #"{"success":false,"message":"Không tìm thấy hồ sơ sinh viên.","data":null,"error":{"code":"Admission.StudentNotFound"}}"#,
            statusCode: 404
        )
        #expect(try await endpoints.verifyEligibility(encryptedStudentCode: "enc2") == false)

        // 200 with populated admission profile object (no explicit isEligible flag) -> eligible (true).
        await mock.enqueueJSON(
            #"{"success":true,"data":{"profileCode":"TT260001D0001","fullName":"Nguyen Van A"}}"#,
            statusCode: 200
        )
        #expect(try await endpoints.verifyEligibility(encryptedStudentCode: "enc3") == true)
    }
}
