import CryptoKit
import Foundation
import Security
import VAUCore

public enum PKCEError: Error, LocalizedError, Equatable, Sendable {
    case randomGenerationFailed(Int32)
    case invalidAuthorizationURL
    case invalidCallbackURL
    case stateMismatch
    case missingAuthorizationCode
    case oauthError(error: String, description: String?)

    public var errorDescription: String? {
        switch self {
        case let .randomGenerationFailed(status): "Secure random generation failed (\(status))"
        case .invalidAuthorizationURL: "Invalid OIDC authorization URL"
        case .invalidCallbackURL: "Invalid OIDC callback URL"
        case .stateMismatch: "OIDC state mismatch"
        case .missingAuthorizationCode: "Missing authorization code"
        case let .oauthError(error, description): description ?? error
        }
    }
}

public enum PKCEGenerator: Sendable {
    public static let defaultScope = "openid profile email offline_access"
    public static let verifierByteCount = 32

    public static func randomBytes(count: Int) throws -> Data {
        precondition(count > 0, "Random byte count must be positive")
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else {
                return errSecAllocate
            }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw PKCEError.randomGenerationFailed(status)
        }
        return bytes
    }

    public static func makeCodeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Base64URL.encode(Data(digest), padded: false)
    }

    public static func makeTransaction(
        environment: AppEnvironment = .production,
        scope: String = defaultScope,
        prompt: String? = nil,
        createdAt: Date = Date()
    ) throws -> OIDCAuthorizationTransaction {
        try makeTransaction(
            issuer: environment.ssoIssuer,
            clientID: environment.ssoClientID,
            redirectURI: environment.ssoRedirectURI,
            scope: scope,
            prompt: prompt,
            createdAt: createdAt
        )
    }

    public static func makeTransaction(
        issuer: URL,
        clientID: String,
        redirectURI: String,
        scope: String = defaultScope,
        prompt: String? = nil,
        createdAt: Date = Date()
    ) throws -> OIDCAuthorizationTransaction {
        let verifier = Base64URL.encode(try randomBytes(count: verifierByteCount), padded: false)
        let challenge = makeCodeChallenge(for: verifier)
        let state = Base64URL.encode(try randomBytes(count: verifierByteCount), padded: false)
        let nonce = Base64URL.encode(try randomBytes(count: verifierByteCount), padded: false)

        let authEndpoint = issuer.appending(path: "protocol/openid-connect/auth")
        guard var components = URLComponents(url: authEndpoint, resolvingAgainstBaseURL: false) else {
            throw PKCEError.invalidAuthorizationURL
        }

        var queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
        ]

        if let trimmedPrompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedPrompt.isEmpty
        {
            queryItems.append(URLQueryItem(name: "prompt", value: trimmedPrompt))
        }

        components.queryItems = queryItems
        guard let authorizeURL = components.url else {
            throw PKCEError.invalidAuthorizationURL
        }

        return OIDCAuthorizationTransaction(
            state: state,
            nonce: nonce,
            codeVerifier: verifier,
            codeChallenge: challenge,
            authorizeURL: authorizeURL,
            redirectURI: redirectURI,
            createdAt: createdAt
        )
    }

    public static func parseCallbackURL(
        _ callbackURL: URL,
        expectedState: String,
        expectedRedirectURI: String
    ) throws -> SilentOIDCLoginResult {
        guard
            let expected = URLComponents(string: expectedRedirectURI),
            let actual = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
            actual.scheme?.lowercased() == expected.scheme?.lowercased(),
            actual.host?.lowercased() == expected.host?.lowercased(),
            actual.path == expected.path
        else {
            throw PKCEError.invalidCallbackURL
        }

        let queryMap = Dictionary(
            (actual.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { _, latest in latest }
        )

        if let error = queryMap["error"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !error.isEmpty
        {
            let description = queryMap["error_description"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw PKCEError.oauthError(
                error: error,
                description: description?.isEmpty == true ? nil : description
            )
        }

        let state = queryMap["state"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !state.isEmpty, state == expectedState else {
            throw PKCEError.stateMismatch
        }

        let code = queryMap["code"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !code.isEmpty else {
            throw PKCEError.missingAuthorizationCode
        }

        return SilentOIDCLoginResult(authorizationCode: code, state: state)
    }
}
