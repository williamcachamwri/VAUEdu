import Foundation
import Testing
import VAUCore
import VAUCrypto
import VAUNetworking

@Suite("OIDCEndpoints")
struct OIDCEndpointsTests {
    @Test func exchangesAuthorizationCodeVerifiesNonceAndResolvesStudentIdentity() async throws {
        let transaction = try PKCEGenerator.makeTransaction(environment: .production)
        let accessToken = makeUnsignedJWT([
            "sub": "acc-2254810128",
            "preferred_username": "2254810128",
            "name": "Nguyen Minh Khang",
            "email": "2254810128@vau.edu.vn",
            "sid": "sid-oidc-1",
            "realm_access": ["roles": ["student"]],
        ])
        let idToken = makeUnsignedJWT([
            "sub": "acc-2254810128",
            "nonce": transaction.nonce,
        ])

        let mock = MockHTTPTransport()
        await mock.enqueueJSON("""
        {
          "access_token": "\(accessToken)",
          "refresh_token": "offline-refresh-token-1",
          "id_token": "\(idToken)",
          "token_type": "Bearer",
          "expires_in": 600,
          "scope": "openid profile email offline_access"
        }
        """)

        let endpoints = OIDCEndpoints(environment: .production, client: HTTPClient(transport: mock))
        let result = try await endpoints.exchangeAuthorizationCode(
            code: "kc-code-99",
            transaction: transaction
        )

        #expect(result.role == .student)
        #expect(result.identity.studentCode == "2254810128")
        #expect(result.identity.accountID == "acc-2254810128")
        #expect(result.tokens.refreshToken == "offline-refresh-token-1")

        let requests = await mock.requests()
        #expect(requests.count == 1)
        #expect(requests[0].url == AppEnvironment.production.oidcTokenURL)
        let formBody = String(data: requests[0].body ?? Data(), encoding: .utf8) ?? ""
        #expect(formBody.contains("grant_type=authorization_code"))
        #expect(formBody.contains("code_verifier=\(transaction.codeVerifier)"))
    }

    @Test func rejectsMissingOfflineAccessAndNonceMismatch() async throws {
        let transaction = try PKCEGenerator.makeTransaction(environment: .production)
        let accessToken = makeUnsignedJWT(["sub": "s1", "user_source": "edu"])
        let badIDToken = makeUnsignedJWT(["sub": "s1", "nonce": "wrong-nonce"])

        let mock = MockHTTPTransport()
        await mock.enqueueJSON("""
        {
          "access_token": "\(accessToken)",
          "refresh_token": "r1",
          "id_token": "\(badIDToken)",
          "expires_in": 300,
          "scope": "openid profile"
        }
        """)

        let endpoints = OIDCEndpoints(client: HTTPClient(transport: mock))
        await #expect(throws: AuthError.offlineAccessRequired) {
            _ = try await endpoints.exchangeAuthorizationCode(code: "c1", transaction: transaction)
        }

        await mock.enqueueJSON("""
        {
          "access_token": "\(accessToken)",
          "refresh_token": "r1",
          "id_token": "\(badIDToken)",
          "expires_in": 300,
          "scope": "openid offline_access"
        }
        """)

        await #expect(throws: AuthError.invalidNonce) {
            _ = try await endpoints.exchangeAuthorizationCode(code: "c2", transaction: transaction)
        }
    }

    @Test func sendsRevokeAndLogoutFormRequests() async throws {
        let mock = MockHTTPTransport()
        await mock.enqueue(HTTPResponse(statusCode: 200))
        await mock.enqueue(HTTPResponse(statusCode: 204))

        let endpoints = OIDCEndpoints(client: HTTPClient(transport: mock))
        try await endpoints.revokeRefreshToken("refresh-xyz")
        try await endpoints.logoutSession(refreshToken: "refresh-xyz", idTokenHint: "id-abc")

        let requests = await mock.requests()
        #expect(requests.count == 2)
        #expect(requests[0].url == AppEnvironment.production.oidcRevokeURL)
        #expect(requests[1].url == AppEnvironment.production.oidcLogoutURL)
    }

    private func makeUnsignedJWT(_ payload: [String: Any]) -> String {
        let header = try! JSONSerialization.data(withJSONObject: ["alg": "none", "typ": "JWT"])
        let body = try! JSONSerialization.data(withJSONObject: payload)
        return "\(Base64URL.encode(header)).\(Base64URL.encode(body)).sig"
    }
}
