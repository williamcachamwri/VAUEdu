import Foundation
import Testing
import VAUCore
import VAUCrypto

@Suite("PKCEGenerator")
struct PKCEGeneratorTests {
    @Test func matchesRFC7636S256Vector() {
        // RFC 7636 Appendix B test vector.
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let expected = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        #expect(PKCEGenerator.makeCodeChallenge(for: verifier) == expected)
    }

    @Test func generatesTransactionWithOfflineAccessAndValidPKCE() throws {
        let transaction = try PKCEGenerator.makeTransaction(environment: .production)

        #expect(transaction.codeVerifier.count == 43)
        #expect(!transaction.codeVerifier.contains("="))
        #expect(!transaction.codeChallenge.contains("="))
        #expect(transaction.codeChallenge == PKCEGenerator.makeCodeChallenge(for: transaction.codeVerifier))
        #expect(transaction.state.count == 43)
        #expect(transaction.nonce.count == 43)
        #expect(transaction.state != transaction.nonce)

        let components = try #require(URLComponents(url: transaction.authorizeURL, resolvingAgainstBaseURL: false))
        #expect(components.host == "sso.vau.edu.vn")
        #expect(components.path == "/realms/vaa-platform/protocol/openid-connect/auth")

        let query = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { _, latest in latest }
        )
        #expect(query["client_id"] == "vaa-portal-app")
        #expect(query["redirect_uri"] == "vn.vaa.edu.portal://oauth/callback")
        #expect(query["response_type"] == "code")
        #expect(query["scope"] == "openid profile email offline_access")
        #expect(query["code_challenge"] == transaction.codeChallenge)
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["state"] == transaction.state)
        #expect(query["nonce"] == transaction.nonce)
    }

    @Test func parsesCallbackURLAndRejectsStateMismatch() throws {
        let redirect = "vn.vaa.edu.portal://oauth/callback"
        let validURL = try #require(URL(string: "\(redirect)?code=auth-code-123&state=expected-state"))
        let parsed = try PKCEGenerator.parseCallbackURL(
            validURL,
            expectedState: "expected-state",
            expectedRedirectURI: redirect
        )
        #expect(parsed.authorizationCode == "auth-code-123")
        #expect(parsed.state == "expected-state")

        let wrongStateURL = try #require(URL(string: "\(redirect)?code=auth-code-123&state=other-state"))
        #expect(throws: PKCEError.stateMismatch) {
            try PKCEGenerator.parseCallbackURL(
                wrongStateURL,
                expectedState: "expected-state",
                expectedRedirectURI: redirect
            )
        }

        let oauthErrorURL = try #require(
            URL(string: "\(redirect)?error=access_denied&error_description=User%20cancelled")
        )
        #expect(throws: PKCEError.oauthError(error: "access_denied", description: "User cancelled")) {
            try PKCEGenerator.parseCallbackURL(
                oauthErrorURL,
                expectedState: "expected-state",
                expectedRedirectURI: redirect
            )
        }
    }
}
