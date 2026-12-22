import Foundation
import os
import VAUCore
import VAUCrypto

public struct OIDCSessionResult: Equatable, Sendable {
    public let tokens: TokenBundle
    public let identity: StudentIdentity
    public let role: UserRole

    public init(tokens: TokenBundle, identity: StudentIdentity, role: UserRole) {
        self.tokens = tokens
        self.identity = identity
        self.role = role
    }
}

public struct OIDCEndpoints: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "OIDCEndpoints"
    )

    // Matches LoginResponseModel._authPayload top-level detection keys in vau.ipa.
    private static let tokenPayloadKeys: Set<String> = [
        "accessToken", "access_token", "refreshToken", "refresh_token", "refresh-token",
        "idToken", "id_token", "tokenType", "token_type", "expiresIn", "expires_in",
        "sessionId", "session_id",
    ]

    public let environment: AppEnvironment
    public let client: HTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient()
    ) {
        self.environment = environment
        self.client = client
    }

    public func exchangeAuthorizationCode(
        code: String,
        transaction: OIDCAuthorizationTransaction,
        now: Date = Date()
    ) async throws -> OIDCSessionResult {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty else {
            throw AuthError.missingAuthorizationCode
        }

        let body = HTTPRequest.formURLEncodedBody([
            ("grant_type", "authorization_code"),
            ("client_id", environment.ssoClientID),
            ("code", trimmedCode),
            ("redirect_uri", transaction.redirectURI),
            ("code_verifier", transaction.codeVerifier),
        ])

        let request = HTTPRequest(
            url: environment.oidcTokenURL,
            method: .post,
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Accept": "application/json",
            ],
            body: body
        )

        let response: HTTPResponse
        do {
            response = try await client.execute(request)
        } catch let error as HTTPError {
            throw mapTokenHTTPError(error, isRefresh: false)
        }

        let payload = try parseAuthPayload(from: response.body)
        let bundle = try buildTokenBundle(from: payload, fallbackRefreshToken: nil, now: now)

        guard bundle.hasRefreshToken else {
            throw AuthError.offlineAccessRequired
        }
        if bundle.scope != nil, !bundle.hasOfflineAccess {
            throw AuthError.offlineAccessRequired
        }

        if let idToken = bundle.idToken {
            do {
                try JWTDecoder.verifyNonce(transaction.nonce, in: idToken)
            } catch {
                throw AuthError.invalidNonce
            }
        }

        let claims: JWTClaims
        do {
            claims = try JWTDecoder.decode(bundle.accessToken)
        } catch {
            throw AuthError.ssoConfigurationError("Invalid access token JWT payload")
        }

        let explicitUserType = JSONExtract.string(payload, keys: ["userType", "user_type"])
        let role: UserRole
        do {
            role = try JWTDecoder.resolveRole(payloadUserType: explicitUserType, claims: claims)
        } catch let jwtError as JWTError {
            if case let .unknownUserRole(raw) = jwtError {
                throw AuthError.unknownUserRole(raw ?? "unknown")
            }
            throw AuthError.unknownUserRole("unknown")
        }

        let identity: StudentIdentity
        do {
            identity = try JWTDecoder.resolveStudentIdentity(
                from: bundle.accessToken,
                role: role,
                fallbackSessionID: bundle.sessionID
            )
        } catch {
            throw AuthError.missingAccountID
        }

        return OIDCSessionResult(tokens: bundle, identity: identity, role: role)
    }

    public func refreshAccessToken(
        refreshToken: String,
        now: Date = Date()
    ) async throws -> TokenBundle {
        let trimmed = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AuthError.noRefreshToken
        }

        let body = HTTPRequest.formURLEncodedBody([
            ("grant_type", "refresh_token"),
            ("client_id", environment.ssoClientID),
            ("refresh_token", trimmed),
        ])

        let request = HTTPRequest(
            url: environment.oidcTokenURL,
            method: .post,
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Accept": "application/json",
            ],
            body: body
        )

        let response: HTTPResponse
        do {
            response = try await client.execute(request)
        } catch let error as HTTPError {
            throw mapTokenHTTPError(error, isRefresh: true)
        }

        let payload = try parseAuthPayload(from: response.body)
        return try buildTokenBundle(from: payload, fallbackRefreshToken: trimmed, now: now)
    }

    public func revokeRefreshToken(_ refreshToken: String) async throws {
        let trimmed = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let body = HTTPRequest.formURLEncodedBody([
            ("client_id", environment.ssoClientID),
            ("token", trimmed),
            ("token_type_hint", "refresh_token"),
        ])

        let request = HTTPRequest(
            url: environment.oidcRevokeURL,
            method: .post,
            headers: ["Content-Type": "application/x-www-form-urlencoded"],
            body: body
        )

        _ = try await client.execute(request)
    }

    public func logoutSession(
        refreshToken: String?,
        idTokenHint: String? = nil
    ) async throws {
        var params: [(String, String)] = [
            ("client_id", environment.ssoClientID),
        ]
        if let refreshToken = refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
           !refreshToken.isEmpty
        {
            params.append(("refresh_token", refreshToken))
        }
        if let idTokenHint = idTokenHint?.trimmingCharacters(in: .whitespacesAndNewlines),
           !idTokenHint.isEmpty
        {
            params.append(("id_token_hint", idTokenHint))
        }

        let request = HTTPRequest(
            url: environment.oidcLogoutURL,
            method: .post,
            headers: ["Content-Type": "application/x-www-form-urlencoded"],
            body: HTTPRequest.formURLEncodedBody(params)
        )

        _ = try await client.execute(request)
    }

    private func parseAuthPayload(from data: Data) throws -> [String: Any] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AuthError.networkError("Malformed OIDC token response")
        }

        if !Self.tokenPayloadKeys.isDisjoint(with: root.keys) {
            return root
        }

        for nestedKey in ["data", "result", "payload", "response"] {
            if let nested = root[nestedKey] as? [String: Any] {
                return root.merging(nested) { _, nestedValue in nestedValue }
            }
        }

        return root
    }

    private func buildTokenBundle(
        from payload: [String: Any],
        fallbackRefreshToken: String?,
        now: Date
    ) throws -> TokenBundle {
        guard let accessToken = JSONExtract.string(payload, keys: ["access_token", "accessToken"]) else {
            throw AuthError.refreshFailed("Missing access_token in OIDC response")
        }

        let refreshToken = JSONExtract.string(
            payload,
            keys: ["refresh_token", "refreshToken", "refresh-token"]
        ) ?? fallbackRefreshToken
        let idToken = JSONExtract.string(payload, keys: ["id_token", "idToken"])
        let tokenType = JSONExtract.string(payload, keys: ["token_type", "tokenType"]) ?? "Bearer"
        let expiresIn = JSONExtract.double(payload, keys: ["expires_in", "expiresIn"]) ?? 300
        let scope = JSONExtract.string(payload, keys: ["scope"])

        let payloadSessionID = JSONExtract.string(
            payload,
            keys: ["session_state", "session_id", "sessionId"]
        )
        let jwtSessionID = (try? JWTDecoder.decode(accessToken))?.sessionID

        return TokenBundle(
            accessToken: accessToken,
            refreshToken: refreshToken,
            idToken: idToken,
            tokenType: tokenType,
            expiresAt: now.addingTimeInterval(max(1, expiresIn)),
            sessionID: payloadSessionID ?? jwtSessionID,
            scope: scope
        )
    }

    private func mapTokenHTTPError(_ error: HTTPError, isRefresh: Bool) -> AuthError {
        Self.logger.error("OIDC token endpoint failed: \(String(describing: error), privacy: .public)")
        switch error {
        case let .httpStatus(code, message, _):
            let detail = message ?? "HTTP \(code)"
            if isRefresh {
                // Only 4xx rejections from Keycloak indicate an invalid or revoked refresh token.
                // 5xx responses are transient server errors and must not wipe the user's Keychain session.
                return (400..<500).contains(code) ? .refreshFailed(detail) : .networkError(detail)
            }
            return .networkError(detail)
        case let .transportError(detail):
            return .networkError(detail)
        default:
            return .networkError("Unexpected OIDC error")
        }
    }
}
