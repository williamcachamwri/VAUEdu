import Foundation
import VAUCore

public enum JWTError: Error, LocalizedError, Equatable, Sendable {
    case malformedToken
    case invalidBase64Payload
    case invalidJSONPayload
    case unknownUserRole(String?)
    case missingNonce
    case nonceMismatch
    case missingAccountID

    public var errorDescription: String? {
        switch self {
        case .malformedToken: "Malformed JWT token"
        case .invalidBase64Payload: "Invalid JWT base64 payload"
        case .invalidJSONPayload: "Invalid JWT JSON payload"
        case let .unknownUserRole(role): "Unknown user role: \(role ?? "none")"
        case .missingNonce: "Missing OIDC nonce in ID token"
        case .nonceMismatch: "OIDC nonce mismatch"
        case .missingAccountID: "Missing account identifier in access token"
        }
    }
}

public struct JWTClaims: Equatable, Sendable {
    public let subject: String?
    public let issuer: String?
    public let nonce: String?
    public let expiresAt: Date?
    public let issuedAt: Date?
    public let sessionID: String?
    public let preferredUsername: String?
    public let email: String?
    public let fullName: String?
    public let accountID: String?
    public let studentCode: String?
    public let lecturerCode: String?
    public let userType: String?
    public let userSource: String?
    public let realmRoles: [String]

    public init(
        subject: String? = nil,
        issuer: String? = nil,
        nonce: String? = nil,
        expiresAt: Date? = nil,
        issuedAt: Date? = nil,
        sessionID: String? = nil,
        preferredUsername: String? = nil,
        email: String? = nil,
        fullName: String? = nil,
        accountID: String? = nil,
        studentCode: String? = nil,
        lecturerCode: String? = nil,
        userType: String? = nil,
        userSource: String? = nil,
        realmRoles: [String] = []
    ) {
        self.subject = subject
        self.issuer = issuer
        self.nonce = nonce
        self.expiresAt = expiresAt
        self.issuedAt = issuedAt
        self.sessionID = sessionID
        self.preferredUsername = preferredUsername
        self.email = email
        self.fullName = fullName
        self.accountID = accountID
        self.studentCode = studentCode
        self.lecturerCode = lecturerCode
        self.userType = userType
        self.userSource = userSource
        self.realmRoles = realmRoles
    }

    public func isExpired(at now: Date = Date(), leeway: TimeInterval = 0) -> Bool {
        guard let expiresAt else { return false }
        return now.addingTimeInterval(leeway) >= expiresAt
    }
}

public enum JWTDecoder: Sendable {
    // Claim lookup order matches JwtSessionIdentityResolver.resolve in vau.ipa.
    private static let accountIDKeys = [
        "sub", "nameid", "user_id", "userId", "username", "unique_name", "lecturerCode",
    ]
    private static let fullNameKeys = [
        "fullName", "name", "displayName", "unique_name", "sub",
    ]
    private static let lecturerCodeKeys = [
        "lecturerCode", "preferred_username", "username", "unique_name", "sub", "userId",
    ]
    private static let studentCodeKeys = [
        "studentCode", "preferred_username", "Username", "username", "sub",
    ]
    private static let sessionIDKeys = [
        "sid",
        "session_id",
        "http://schemas.microsoft.com/ws/2008/06/identity/claims/sessionid",
    ]

    public static func decode(_ token: String) throws -> JWTClaims {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let segments = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count == 3, !segments[0].isEmpty, !segments[1].isEmpty else {
            throw JWTError.malformedToken
        }

        guard let payloadData = Base64URL.decode(String(segments[1])) else {
            throw JWTError.invalidBase64Payload
        }

        guard
            let object = try? JSONSerialization.jsonObject(with: payloadData),
            let payload = object as? [String: Any]
        else {
            throw JWTError.invalidJSONPayload
        }

        return JWTClaims(
            subject: firstString(in: payload, keys: ["sub"]),
            issuer: firstString(in: payload, keys: ["iss"]),
            nonce: firstString(in: payload, keys: ["nonce"]),
            expiresAt: parseNumericDate(payload["exp"]),
            issuedAt: parseNumericDate(payload["iat"]),
            sessionID: firstString(in: payload, keys: sessionIDKeys),
            preferredUsername: firstString(in: payload, keys: ["preferred_username"]),
            email: firstString(in: payload, keys: ["email"]),
            fullName: firstString(in: payload, keys: fullNameKeys),
            accountID: firstString(in: payload, keys: accountIDKeys),
            studentCode: firstString(in: payload, keys: studentCodeKeys),
            lecturerCode: firstString(in: payload, keys: lecturerCodeKeys),
            userType: firstString(in: payload, keys: ["userType", "user_type"]),
            userSource: firstString(in: payload, keys: ["user_source"]),
            realmRoles: extractRealmRoles(from: payload)
        )
    }

    /// Resolves role using exact vau.ipa precedence:
    /// userType/user_type -> realm_access.roles (staff/teacher over student) -> user_source (hrm/edu).
    public static func resolveRole(
        payloadUserType: String? = nil,
        claims: JWTClaims
    ) throws -> UserRole {
        let explicitType = trimmedNonEmpty(payloadUserType) ?? trimmedNonEmpty(claims.userType)
        if let explicitType {
            guard let role = UserRole.fromWireValue(explicitType) else {
                throw JWTError.unknownUserRole(explicitType)
            }
            return role
        }

        let lowercasedRoles = Set(claims.realmRoles.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        if lowercasedRoles.contains("staff") || lowercasedRoles.contains("teacher") {
            return .staff
        }
        if lowercasedRoles.contains("student") {
            return .student
        }

        if let source = trimmedNonEmpty(claims.userSource)?.lowercased() {
            if source == "hrm" { return .staff }
            if source == "edu" { return .student }
            throw JWTError.unknownUserRole(source)
        }

        throw JWTError.unknownUserRole(nil)
    }

    public static func verifyNonce(_ expectedNonce: String, in idToken: String) throws {
        let expected = expectedNonce.trimmingCharacters(in: .whitespacesAndNewlines)
        let claims = try decode(idToken)
        guard let tokenNonce = claims.nonce, !tokenNonce.isEmpty else {
            throw JWTError.missingNonce
        }
        guard tokenNonce == expected else {
            throw JWTError.nonceMismatch
        }
    }

    public static func resolveStudentIdentity(
        from accessToken: String,
        role: UserRole,
        fallbackSessionID: String? = nil
    ) throws -> StudentIdentity {
        let claims = try decode(accessToken)
        guard let accountID = claims.accountID else {
            throw JWTError.missingAccountID
        }

        let studentCode = claims.studentCode ?? accountID
        let fullName = claims.fullName ?? studentCode
        let sessionID = trimmedNonEmpty(fallbackSessionID) ?? claims.sessionID

        return StudentIdentity(
            accountID: accountID,
            studentCode: studentCode,
            fullName: fullName,
            email: claims.email,
            role: role,
            sessionID: sessionID
        )
    }

    private static func firstString(in payload: [String: Any], keys: [String]) -> String? {
        for key in keys {
            guard let raw = payload[key] else { continue }
            if let text = raw as? String, let clean = trimmedNonEmpty(text) {
                return clean
            }
            if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                let text = number.stringValue
                if !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    private static func extractRealmRoles(from payload: [String: Any]) -> [String] {
        guard
            let realmAccess = payload["realm_access"] as? [String: Any],
            let roles = realmAccess["roles"] as? [Any]
        else {
            return []
        }

        return roles.compactMap { element -> String? in
            if let text = element as? String {
                return trimmedNonEmpty(text)
            }
            if let convertible = element as? CustomStringConvertible {
                return trimmedNonEmpty(convertible.description)
            }
            return nil
        }
    }

    private static func parseNumericDate(_ value: Any?) -> Date? {
        if let seconds = value as? TimeInterval {
            return Date(timeIntervalSince1970: seconds)
        }
        if let integer = value as? Int {
            return Date(timeIntervalSince1970: TimeInterval(integer))
        }
        if let text = value as? String, let seconds = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
