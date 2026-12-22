import Foundation

public enum UserRole: String, Codable, Hashable, Sendable, CaseIterable {
    case student
    case staff

    public static func fromWireValue(_ raw: String) -> UserRole? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "student":
            .student
        case "staff":
            .staff
        default:
            nil
        }
    }
}

public struct TokenBundle: Codable, Hashable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let idToken: String?
    public let tokenType: String
    public let expiresAt: Date
    public let sessionID: String?
    public let scope: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        idToken: String? = nil,
        tokenType: String = "Bearer",
        expiresAt: Date,
        sessionID: String? = nil,
        scope: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.idToken = idToken
        self.tokenType = tokenType
        self.expiresAt = expiresAt
        self.sessionID = sessionID
        self.scope = scope
    }

    public func isExpired(at now: Date = Date(), leeway: TimeInterval = 30) -> Bool {
        now.addingTimeInterval(leeway) >= expiresAt
    }

    public var hasRefreshToken: Bool {
        guard let refreshToken else { return false }
        return !refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var hasOfflineAccess: Bool {
        guard let scope else { return false }
        return scope.split(whereSeparator: \.isWhitespace).contains("offline_access")
    }
}

public enum SessionMode: Codable, Hashable, Sendable {
    case live(TokenBundle)
    case demo

    public var isDemo: Bool {
        if case .demo = self { return true }
        return false
    }

    public var tokens: TokenBundle? {
        if case let .live(bundle) = self { return bundle }
        return nil
    }
}

public struct StudentIdentity: Codable, Hashable, Sendable {
    public let accountID: String
    public let studentCode: String
    public let fullName: String
    public let email: String?
    public let role: UserRole
    public let sessionID: String?

    public init(
        accountID: String,
        studentCode: String,
        fullName: String,
        email: String? = nil,
        role: UserRole = .student,
        sessionID: String? = nil
    ) {
        self.accountID = accountID
        self.studentCode = studentCode
        self.fullName = fullName
        self.email = email
        self.role = role
        self.sessionID = sessionID
    }

    /// Matches vau.ipa LibraryReadingStore namespace (`library.reading.<Uri.encodeComponent(accountId)>`).
    public var libraryReadingStorageKey: String {
        let encoded = Self.encodeComponent(accountID)
        return "library.reading.\(encoded)"
    }

    private static let unreservedComponentCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    private static func encodeComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreservedComponentCharacters) ?? value
    }
}

public struct SessionContext: Codable, Hashable, Sendable {
    public let mode: SessionMode
    public let identity: StudentIdentity
    public let profileConfirmed: Bool

    public init(
        mode: SessionMode,
        identity: StudentIdentity,
        profileConfirmed: Bool = true
    ) {
        self.mode = mode
        self.identity = identity
        self.profileConfirmed = profileConfirmed
    }

    public func withProfileConfirmed(_ confirmed: Bool) -> SessionContext {
        SessionContext(mode: mode, identity: identity, profileConfirmed: confirmed)
    }

    public func replacingTokens(_ tokens: TokenBundle) -> SessionContext {
        SessionContext(mode: .live(tokens), identity: identity, profileConfirmed: profileConfirmed)
    }
}

public struct SecurityFinding: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case jailbreakPath
        case suspiciousURLScheme
        case sandboxWriteViolation
        case debuggerAttached
        case dynamicLibraryInjection
        case unknown
    }

    public enum Severity: String, Codable, Hashable, Sendable {
        case advisory
        case blocking
    }

    public let id: String
    public let kind: Kind
    public let severity: Severity
    public let detail: String

    public init(
        id: String,
        kind: Kind,
        severity: Severity = .advisory,
        detail: String
    ) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.detail = detail
    }
}

public enum SessionState: Equatable, Sendable {
    case launching
    case securityBlocked(reasons: [SecurityFinding])
    case onboarding
    case unauthenticated(lastUsername: String?, biometricAvailable: Bool)
    case authenticated(SessionContext)
    case unsupportedRole(roleName: String)
    case sessionExpired(reason: String)

    public var context: SessionContext? {
        if case let .authenticated(context) = self {
            return context
        }
        return nil
    }

    public var isAuthenticated: Bool {
        context != nil
    }
}

public struct OIDCAuthorizationTransaction: Equatable, Sendable {
    public let state: String
    public let nonce: String
    public let codeVerifier: String
    public let codeChallenge: String
    public let authorizeURL: URL
    public let redirectURI: String
    public let createdAt: Date

    public init(
        state: String,
        nonce: String,
        codeVerifier: String,
        codeChallenge: String,
        authorizeURL: URL,
        redirectURI: String,
        createdAt: Date = Date()
    ) {
        self.state = state
        self.nonce = nonce
        self.codeVerifier = codeVerifier
        self.codeChallenge = codeChallenge
        self.authorizeURL = authorizeURL
        self.redirectURI = redirectURI
        self.createdAt = createdAt
    }
}

public enum AuthError: Error, Equatable, Sendable {
    case emptyUsername
    case emptyPassword
    case invalidCredentials
    case accountLocked
    case accountDisabled
    case accountActionRequired(URL?)
    case ssoConfigurationError(String)
    case invalidState
    case missingAuthorizationCode
    case invalidNonce
    case offlineAccessRequired
    case unknownUserRole(String)
    case unsupportedRole(UserRole)
    case missingAccountID
    case noRefreshToken
    case refreshFailed(String)
    case sessionExpired(String)
    case biometricUnavailable
    case biometricDisabled
    case biometricFailed(String)
    case biometricPersistenceFailed(String)
    case cancelled
    case networkError(String)
}
