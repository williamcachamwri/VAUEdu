import Foundation
import os
import VAUCore

public struct ExternalWebCredentials: Codable, Equatable, Sendable {
    public let username: String
    public let password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct BiometricTokenVault: Sendable {
    public static let defaultService = "vn.vau.edu.biometric_vault"
    public static let offlineTokenKey = "offline_token"
    public static let webCredentialsKey = "biometric_web_credentials"

    private let store: KeychainStore

    public init(
        backend: any KeychainBackend = SecurityKeychainBackend(),
        service: String = defaultService,
        protection: KeychainProtection = .biometryCurrentSetAfterFirstUnlock
    ) {
        self.store = KeychainStore(
            backend: backend,
            service: service,
            protection: protection
        )
    }

    public func saveOfflineToken(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AuthError.noRefreshToken
        }
        try store.writeString(trimmed, forKey: Self.offlineTokenKey)
    }

    public func loadOfflineToken() throws -> String? {
        guard let raw = try store.readString(forKey: Self.offlineTokenKey) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func saveWebCredentials(_ credentials: ExternalWebCredentials) throws {
        try store.writeCodable(credentials, forKey: Self.webCredentialsKey)
    }

    public func loadWebCredentials() throws -> ExternalWebCredentials? {
        try store.readCodable(ExternalWebCredentials.self, forKey: Self.webCredentialsKey)
    }

    public func deleteWebCredentials() throws {
        try store.delete(forKey: Self.webCredentialsKey)
    }

    public func hasOfflineToken() -> Bool {
        (try? loadOfflineToken()) != nil
    }

    public func deleteOfflineToken() throws {
        try store.delete(forKey: Self.offlineTokenKey)
    }

    public func clear() throws {
        try store.clearService()
    }
}

public struct SessionVault: Sendable {
    public static let defaultService = "com.vinhkhang.vau.edu.session"

    private enum Key {
        static let tokenBundle = "token_bundle"
        static let userType = "user_type"
        static let rememberMe = "remember_me"
        static let rememberedUsername = "remembered_username"
        static let biometricEnabled = "biometric_enabled"
        static let biometricTokenLocked = "biometric_token_locked"
        static let externalWebCredentials = "external_web_credentials"
        static let admissionAESKey = "admission_aes_key"
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "SessionVault"
    )

    private let store: KeychainStore
    public let biometricVault: BiometricTokenVault

    public init(
        backend: any KeychainBackend = SecurityKeychainBackend(),
        sessionService: String = defaultService,
        biometricService: String = BiometricTokenVault.defaultService
    ) {
        self.store = KeychainStore(
            backend: backend,
            service: sessionService,
            protection: .standardAfterFirstUnlock
        )
        self.biometricVault = BiometricTokenVault(
            backend: backend,
            service: biometricService
        )
    }

    public func saveTokens(_ bundle: TokenBundle) throws {
        try store.writeCodable(bundle, forKey: Key.tokenBundle)
    }

    public func loadTokens() throws -> TokenBundle? {
        try store.readCodable(TokenBundle.self, forKey: Key.tokenBundle)
    }

    public func deleteTokens() throws {
        try store.delete(forKey: Key.tokenBundle)
    }

    public func saveUserRole(_ role: UserRole) throws {
        try store.writeString(role.rawValue, forKey: Key.userType)
    }

    public func loadUserRole() throws -> UserRole? {
        guard let raw = try store.readString(forKey: Key.userType) else {
            return nil
        }
        return UserRole.fromWireValue(raw)
    }

    public func setRememberMe(_ enabled: Bool) throws {
        try store.writeString(enabled ? "true" : "false", forKey: Key.rememberMe)
    }

    public func isRememberMeEnabled() -> Bool {
        (try? store.readString(forKey: Key.rememberMe)) == "true"
    }

    public func saveRememberedUsername(_ username: String?) throws {
        guard let username else {
            try store.delete(forKey: Key.rememberedUsername)
            return
        }
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try store.delete(forKey: Key.rememberedUsername)
        } else {
            try store.writeString(trimmed, forKey: Key.rememberedUsername)
        }
    }

    public func loadRememberedUsername() -> String? {
        try? store.readString(forKey: Key.rememberedUsername)
    }

    public func setBiometricEnabled(_ enabled: Bool) throws {
        try store.writeString(enabled ? "true" : "false", forKey: Key.biometricEnabled)
        if !enabled {
            try store.writeString("false", forKey: Key.biometricTokenLocked)
            try biometricVault.clear()
        }
    }

    public func isBiometricEnabled() -> Bool {
        (try? store.readString(forKey: Key.biometricEnabled)) == "true"
    }

    public func isBiometricTokenLocked() -> Bool {
        (try? store.readString(forKey: Key.biometricTokenLocked)) == "true"
    }

    /// Moves the active offline refresh token (and optional SSO credentials) into the isolated biometric Keychain vault.
    public func lockActiveRefreshTokenForBiometrics() throws {
        guard
            let bundle = try loadTokens(),
            let refreshToken = bundle.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
            !refreshToken.isEmpty
        else {
            throw AuthError.noRefreshToken
        }

        try biometricVault.saveOfflineToken(refreshToken)
        if let webCreds = try? loadExternalWebCredentials() {
            try? biometricVault.saveWebCredentials(webCreds)
        }
        try store.writeString("true", forKey: Key.biometricEnabled)
        try store.writeString("true", forKey: Key.biometricTokenLocked)
        Self.logger.notice("Locked offline refresh token into biometric vault")
    }

    public func unlockBiometricOfflineToken() throws -> String? {
        guard isBiometricEnabled(), isBiometricTokenLocked() else {
            return nil
        }
        return try biometricVault.loadOfflineToken()
    }

    public func unlockBiometricWebCredentials() throws -> ExternalWebCredentials? {
        guard isBiometricEnabled(), isBiometricTokenLocked() else {
            return nil
        }
        return try biometricVault.loadWebCredentials()
    }

    public func saveExternalWebCredentials(_ credentials: ExternalWebCredentials) throws {
        try store.writeCodable(credentials, forKey: Key.externalWebCredentials)
    }

    public func loadExternalWebCredentials() throws -> ExternalWebCredentials? {
        try store.readCodable(ExternalWebCredentials.self, forKey: Key.externalWebCredentials)
    }

    public func clearExternalWebCredentials() throws {
        try store.delete(forKey: Key.externalWebCredentials)
    }

    public func saveAdmissionEncryptionKey(_ base64Key: String) throws {
        let trimmed = base64Key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try store.delete(forKey: Key.admissionAESKey)
        } else {
            try store.writeString(trimmed, forKey: Key.admissionAESKey)
        }
    }

    public func loadAdmissionEncryptionKey() -> String? {
        try? store.readString(forKey: Key.admissionAESKey)
    }

    public func clearActiveSession(
        preserveRememberedUsername: Bool = true,
        preserveBiometricVault: Bool = false
    ) throws {
        try store.delete(forKey: Key.tokenBundle)
        try store.delete(forKey: Key.userType)
        try store.delete(forKey: Key.externalWebCredentials)

        if !preserveRememberedUsername {
            try store.delete(forKey: Key.rememberedUsername)
            try store.delete(forKey: Key.rememberMe)
        }

        if !preserveBiometricVault {
            try store.writeString("false", forKey: Key.biometricEnabled)
            try store.writeString("false", forKey: Key.biometricTokenLocked)
            try biometricVault.clear()
        }
    }
}
