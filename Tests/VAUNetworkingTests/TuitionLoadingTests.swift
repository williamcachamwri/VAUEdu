import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("Tuition loading")
struct TuitionLoadingTests {
    private func endpoints(_ transport: MockHTTPTransport) throws -> TuitionEndpoints {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(TokenBundle(accessToken: "initial", refreshToken: "test",
                                         expiresAt: Date().addingTimeInterval(600)))
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, refreshHandler: { _ in
            TokenBundle(accessToken: "renewed", refreshToken: "test", expiresAt: Date().addingTimeInterval(600))
        })
        let client = AuthenticatedHTTPClient(client: HTTPClient(transport: transport), refreshCoordinator: coordinator)
        return TuitionEndpoints(client: client)
    }

    @Test func validMobileResponseNeverStartsPortalLogin() async throws {
        let mock = MockHTTPTransport()
        let api = try endpoints(mock)
        await mock.enqueueJSON(#"{"data":{"success":true,"data":{"studentCode":"S","courseSections":[]}}}"#)
        let overview = try await api.fetchOverview(studentCode: "S", semesterID: 12)
        #expect(overview.courseSections.isEmpty)
        #expect(await mock.requests().count == 1)
    }

    @Test func mobileRefreshCanRecoverWithoutChangingMode() async throws {
        let mock = MockHTTPTransport()
        let api = try endpoints(mock)
        await mock.enqueue(HTTPResponse(statusCode: 401))
        await mock.enqueueJSON(#"{"courseSections":[]}"#)
        _ = try await api.fetchOverview(studentCode: "S", semesterID: 12)
        let requests = await mock.requests()
        #expect(requests.count == 2)
        #expect(requests.last?.headers["Authorization"] == "Bearer renewed")
    }

    @Test func persistent401StopsRenewalUntilRecovery() async throws {
        let mock = MockHTTPTransport()
        let api = try endpoints(mock)
        for _ in 0..<3 { await mock.enqueue(HTTPResponse(statusCode: 401)) }
        for expectedCount in [2, 3] {
            await #expect(throws: HTTPError.httpStatus(code: 401, message: nil, body: Data())) {
                _ = try await api.fetchOverview(studentCode: "S", semesterID: 12)
            }
            #expect(await mock.requests().count == expectedCount)
        }
        let reads = await mock.requests()
        #expect(reads.allSatisfy { $0.url == reads[0].url && !$0.followRedirects && $0.headers["Cookie"] == nil })
        await mock.enqueueJSON(#"{"studentCode":"S","items":[]}"#)
        _ = try await api.fetchOverview(studentCode: "S", semesterID: 12)
        await mock.enqueue(HTTPResponse(statusCode: 401))
        await mock.enqueueJSON(#"{"courseSections":[]}"#)
        _ = try await api.fetchOverview(studentCode: "S", semesterID: 12)
        #expect(await mock.requests().count == 6)
    }

    @Test func rejectedExtensionIsNeverReplayed() async throws {
        let mock = MockHTTPTransport()
        let api = try endpoints(mock)
        await mock.enqueue(HTTPResponse(statusCode: 401))
        await #expect(throws: HTTPError.httpStatus(code: 401, message: nil, body: Data())) {
            _ = try await api.updateExtensions(studentCode: "S", items: [
                TuitionExtensionUpdateItem(courseSectionCode: "A", tuitionExtensionDate: Date())
            ])
        }
        let requests = await mock.requests()
        #expect(requests.count == 1)
        #expect(requests.first?.method == .put)
    }

    @Test func noPortalFallbackOnDeniedAccessRedirectOrNetworkFailure() async throws {
        let mock = MockHTTPTransport()
        let api = try endpoints(mock)
        await mock.enqueue(HTTPResponse(statusCode: 403))
        await mock.enqueue(HTTPResponse(statusCode: 302))
        await mock.enqueueError(HTTPError.transportError("Offline"))
        for expected in [HTTPError.httpStatus(code: 403, message: nil, body: Data()),
                         .redirectBlocked(statusCode: 302, location: nil), .transportError("Offline")] {
            await #expect(throws: expected) {
                _ = try await api.fetchOverview(studentCode: "S", semesterID: 12)
            }
        }
        #expect(await mock.requests().count == 3)
    }

    @Test func malformedOrUnrelatedDataDoesNotBecomeAnEmptyLedger() async throws {
        let mock = MockHTTPTransport()
        let api = try endpoints(mock)
        for json in [#"{"studentCode":"X","courseSections":[]}"#, #"{"message":"missing"}"#,
                     #"{"success":false,"statusCode":403}"#, #"{"data":null,"success":true}"#] {
            await mock.enqueueJSON(json)
            await #expect(throws: BFFDecodeError.self) {
                _ = try await api.fetchOverview(studentCode: "S", semesterID: 12)
            }
        }
    }

    @Test func offlineCacheIsNeverUsedToHideAnAccessDenial() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let mock = MockHTTPTransport()
        let repo = try LiveStudentRepository(authenticatedClient: endpoints(mock).client,
                                             cacheStore: LocalCacheStore(directoryURL: directory))
        await mock.enqueueJSON(#"{"studentCode":"S","courseSections":[]}"#)
        let fresh = try await repo.fetchTuitionOverview(studentCode: "S", semesterID: 12)
        #expect(!fresh.isStale)
        await mock.enqueueError(HTTPError.transportError("Offline"))
        let offline = try await repo.fetchTuitionOverview(studentCode: "S", semesterID: 12)
        #expect(offline.isStale)
        for code in [401, 401, 403] { await mock.enqueue(HTTPResponse(statusCode: code)) }
        for code in [401, 403] {
            await #expect(throws: HTTPError.httpStatus(code: code, message: nil, body: Data())) {
                _ = try await repo.fetchTuitionOverview(studentCode: "S", semesterID: 12)
            }
        }
        await mock.enqueueError(HTTPError.transportError("Offline"))
        await #expect(throws: HTTPError.transportError("Offline")) {
            _ = try await repo.fetchTuitionOverview(studentCode: "S", semesterID: 12)
        }
        await mock.enqueueJSON(#"{"success":false,"statusCode":401}"#)
        await #expect(throws: BFFDecodeError.self) {
            _ = try await repo.fetchTuitionOverview(studentCode: "S", semesterID: 12)
        }
    }
}
