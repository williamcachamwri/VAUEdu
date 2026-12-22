import Foundation
import Synchronization
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("TokenRefreshCoordinator")
struct TokenRefreshCoordinatorTests {
    @Test func deduplicatesConcurrent401RequestsIntoSingleRefreshCall() async throws {
        let keychain = MemoryKeychainBackend()
        let vault = SessionVault(backend: keychain)
        try vault.saveTokens(
            TokenBundle(
                accessToken: "expired-token",
                refreshToken: "offline-refresh-1",
                expiresAt: Date().addingTimeInterval(-60),
                scope: "openid offline_access"
            )
        )

        let refreshCallCount = Mutex<Int>(0)
        let mockTransport = MockHTTPTransport { request in
            if request.url == AppEnvironment.production.oidcTokenURL {
                refreshCallCount.withLock { $0 += 1 }
                try await Task.sleep(for: .milliseconds(40))
                let body = """
                {
                  "access_token": "fresh-token-v2",
                  "refresh_token": "offline-refresh-2",
                  "expires_in": 900,
                  "scope": "openid offline_access"
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            }

            if request.headers["Authorization"] == "Bearer fresh-token-v2" {
                return HTTPResponse(statusCode: 200, body: Data(#"{"ok":true}"#.utf8))
            }
            return HTTPResponse(statusCode: 401, body: Data())
        }

        let httpClient = HTTPClient(transport: mockTransport)
        let oidc = OIDCEndpoints(environment: .production, client: httpClient)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: oidc)
        let authed = AuthenticatedHTTPClient(client: httpClient, refreshCoordinator: coordinator)

        let targets: [(URL, String)] = [
            (AppEnvironment.production.portalBaseURL, "/api/user/get-summary-profile"),
            (AppEnvironment.production.portalBaseURL, "/api/academic/weekly-schedule"),
            (AppEnvironment.production.bffBaseURL, "/api/v1/mobile/exam/schedule/by-day"),
            (AppEnvironment.production.portalBaseURL, "/api/news"),
            (AppEnvironment.production.portalBaseURL, "/api/academic/results"),
            (AppEnvironment.production.portalBaseURL, "/api/attendance/students/history"),
            (AppEnvironment.production.portalBaseURL, "/api/personal-profile/me"),
            (AppEnvironment.production.portalBaseURL, "/api/academic/semesters"),
        ]

        let responses = try await withThrowingTaskGroup(of: HTTPResponse.self) { group in
            for (baseURL, path) in targets {
                let request = try HTTPRequest.make(baseURL: baseURL, path: path)
                group.addTask {
                    try await authed.execute(request)
                }
            }
            var collected: [HTTPResponse] = []
            for try await response in group {
                collected.append(response)
            }
            return collected
        }

        #expect(responses.count == targets.count)
        #expect(responses.allSatisfy { $0.statusCode == 200 })
        #expect(refreshCallCount.withLock { $0 } == 1)
        #expect(try vault.loadTokens()?.accessToken == "fresh-token-v2")
        #expect(try vault.loadTokens()?.refreshToken == "offline-refresh-2")
    }

    @Test func failsCleanlyAndNotifiesOnceWhenRefreshTokenMissingOrRejected() async throws {
        let keychain = MemoryKeychainBackend()
        let vault = SessionVault(backend: keychain)
        try vault.saveTokens(
            TokenBundle(
                accessToken: "expired-only",
                refreshToken: nil,
                expiresAt: Date().addingTimeInterval(-10)
            )
        )

        let expiredReasons = Mutex<[String]>([])
        let coordinator = TokenRefreshCoordinator(
            sessionVault: vault,
            refreshHandler: { _ in
                Issue.record("Refresh handler must not run when refresh token is nil")
                throw AuthError.refreshFailed("unexpected")
            },
            onSessionExpired: { reason in
                expiredReasons.withLock { $0.append(reason) }
            }
        )

        await #expect(throws: AuthError.noRefreshToken) {
            _ = try await coordinator.refreshIfNeeded(failedAccessToken: "expired-only")
        }
        #expect(expiredReasons.withLock { $0.count } == 1)
    }

    @Test func skipsRedundantRefreshWhenTokenAlreadyRotated() async throws {
        let keychain = MemoryKeychainBackend()
        let vault = SessionVault(backend: keychain)
        try vault.saveTokens(
            TokenBundle(
                accessToken: "already-fresh-token",
                refreshToken: "r1",
                expiresAt: Date().addingTimeInterval(600)
            )
        )

        let calls = Mutex<Int>(0)
        let coordinator = TokenRefreshCoordinator(
            sessionVault: vault,
            refreshHandler: { _ in
                calls.withLock { $0 += 1 }
                throw AuthError.refreshFailed("should not run")
            }
        )

        let bundle = try await coordinator.refreshIfNeeded(failedAccessToken: "stale-old-token")
        #expect(bundle.accessToken == "already-fresh-token")
        #expect(calls.withLock { $0 } == 0)
    }

    @Test func propagatesHTTP401InsteadOfFakeSessionExpiredWhenEndpointRejectsFreshToken() async throws {
        let keychain = MemoryKeychainBackend()
        let vault = SessionVault(backend: keychain)
        try vault.saveTokens(
            TokenBundle(
                accessToken: "initial-token",
                refreshToken: "offline-refresh-1",
                expiresAt: Date().addingTimeInterval(600),
                scope: "openid offline_access"
            )
        )

        let expiredCalls = Mutex<Int>(0)
        let mockTransport = MockHTTPTransport { request in
            if request.url == AppEnvironment.production.oidcTokenURL {
                let body = """
                {
                  "access_token": "fresh-token-v2",
                  "refresh_token": "offline-refresh-2",
                  "expires_in": 900,
                  "scope": "openid offline_access"
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            }
            return HTTPResponse(
                statusCode: 401,
                headers: ["Content-Type": "application/json"],
                body: Data(#"{"message":"Unauthorized."}"#.utf8)
            )
        }

        let httpClient = HTTPClient(transport: mockTransport)
        let oidc = OIDCEndpoints(environment: .production, client: httpClient)
        let coordinator = TokenRefreshCoordinator(
            sessionVault: vault,
            oidcEndpoints: oidc,
            onSessionExpired: { _ in
                expiredCalls.withLock { $0 += 1 }
            }
        )
        let authed = AuthenticatedHTTPClient(client: httpClient, refreshCoordinator: coordinator)
        let request = try HTTPRequest.make(
            baseURL: AppEnvironment.production.portalBaseURL,
            path: "/bff/v1/integrations/students/by-code/2254810128/tuition-extension"
        )

        do {
            _ = try await authed.execute(request)
            Issue.record("Expected HTTP 401 status error after fresh token retry")
        } catch let httpError as HTTPError {
            guard case let .httpStatus(code, message, _) = httpError else {
                Issue.record("Unexpected HTTPError variant: \(httpError)")
                return
            }
            #expect(code == 401)
            #expect(message == "Unauthorized.")
        } catch {
            Issue.record("Must not misclassify single-endpoint 401 as AuthError: \(error)")
        }

        #expect(expiredCalls.withLock { $0 } == 0)
        #expect(try vault.loadTokens()?.accessToken == "fresh-token-v2")
    }

    @Test func transientRefreshNetworkErrorDoesNotExpireSessionOrDeleteTokens() async throws {
        let keychain = MemoryKeychainBackend()
        let vault = SessionVault(backend: keychain)
        try vault.saveTokens(
            TokenBundle(
                accessToken: "expired-token",
                refreshToken: "offline-refresh-1",
                expiresAt: Date().addingTimeInterval(-30),
                scope: "openid offline_access"
            )
        )

        let expiredCalls = Mutex<Int>(0)
        let mockTransport = MockHTTPTransport { _ in
            throw HTTPError.transportError("The Internet connection appears to be offline.")
        }
        let httpClient = HTTPClient(transport: mockTransport)
        let oidc = OIDCEndpoints(environment: .production, client: httpClient)
        let coordinator = TokenRefreshCoordinator(
            sessionVault: vault,
            oidcEndpoints: oidc,
            onSessionExpired: { _ in
                expiredCalls.withLock { $0 += 1 }
            }
        )

        do {
            _ = try await coordinator.validAccessToken()
            Issue.record("Expected network error on offline refresh")
        } catch let authError as AuthError {
            guard case .networkError = authError else {
                Issue.record("Expected AuthError.networkError, got \(authError)")
                return
            }
        }

        #expect(expiredCalls.withLock { $0 } == 0)
        #expect(try vault.loadTokens()?.refreshToken == "offline-refresh-1")
    }
}
