import Foundation

public enum BiometricKind: String, Codable, Hashable, Sendable, CaseIterable {
    case faceID
    case touchID
    case opticID
    case none

    public var symbolName: String {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        case .none: "lock"
        }
    }

    public func signInTitle(language: AppLanguage) -> String {
        switch self {
        case .faceID: L10n.string("auth.login.face_id", language: language)
        case .touchID: L10n.string("auth.login.touch_id", language: language)
        case .opticID: language == .en ? "Sign In with Optic ID" : "Đăng nhập bằng Optic ID"
        case .none: L10n.string("auth.login.face_id", language: language)
        }
    }

    public func toggleTitle(language: AppLanguage) -> String {
        switch self {
        case .faceID: L10n.string("personal.face_id", language: language)
        case .touchID: L10n.string("personal.touch_id", language: language)
        case .opticID: language == .en ? "Sign In with Optic ID" : "Đăng nhập bằng Optic ID"
        case .none: L10n.string("personal.face_id", language: language)
        }
    }
}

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

public enum AuthError: Error, LocalizedError, Equatable, Sendable {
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

    public var errorDescription: String? {
        switch self {
        case .emptyUsername:
            return "Vui lòng nhập Mã số sinh viên (MSSV)."
        case .emptyPassword:
            return "Vui lòng nhập mật khẩu."
        case .invalidCredentials:
            return "Tài khoản hoặc mật khẩu không chính xác."
        case .accountLocked:
            return "Tài khoản đang bị tạm khóa. Vui lòng thử lại sau."
        case .accountDisabled:
            return "Tài khoản hiện đang bị vô hiệu hóa."
        case .accountActionRequired:
            return "Tài khoản cần xác minh hoặc đổi mật khẩu trên cổng SSO."
        case let .ssoConfigurationError(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Cấu hình đăng nhập SSO không hợp lệ." : "Lỗi cấu hình SSO: \(trimmed)"
        case .invalidState, .missingAuthorizationCode, .invalidNonce, .missingAccountID:
            return "Không thể hoàn tất phiên đăng nhập SSO. Vui lòng thử lại."
        case .offlineAccessRequired:
            return "Vui lòng đăng nhập lại bằng mật khẩu để cấp mới phiên truy cập."
        case let .unknownUserRole(raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Không xác định được vai trò tài khoản." : "Vai trò tài khoản không hợp lệ (\(trimmed))."
        case let .unsupportedRole(role):
            return "Ứng dụng hiện chỉ hỗ trợ tài khoản sinh viên (nhận vai trò \(role.rawValue))."
        case .noRefreshToken:
            return "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại."
        case let .refreshFailed(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Không thể gia hạn phiên đăng nhập. Vui lòng đăng nhập lại." : "Không thể gia hạn phiên đăng nhập: \(trimmed)"
        case let .sessionExpired(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại." : "Phiên đăng nhập đã hết hạn (\(trimmed)). Vui lòng đăng nhập lại."
        case .biometricUnavailable:
            return "Thiết bị không hỗ trợ Face ID hoặc Touch ID."
        case .biometricDisabled:
            return "Đăng nhập sinh trắc học chưa được bật."
        case let .biometricFailed(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Xác thực sinh trắc học không thành công." : trimmed
        case let .biometricPersistenceFailed(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Không thể lưu phiên sinh trắc học vào Keychain." : trimmed
        case .cancelled:
            return "Đã hủy đăng nhập."
        case let .networkError(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Không thể kết nối máy chủ. Vui lòng kiểm tra mạng." : "Lỗi kết nối: \(trimmed)"
        }
    }
}
