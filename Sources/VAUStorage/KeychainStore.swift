import Foundation
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif
import os
import Security
import Synchronization

public enum KeychainError: Error, LocalizedError, Equatable, Sendable {
    case unexpectedStatus(Int32)
    case invalidUTF8Data
    case encodingFailed
    case decodingFailed
    case accessControlCreationFailed

    public var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status): "Keychain error (OSStatus \(status))"
        case .invalidUTF8Data: "Invalid UTF-8 data in Keychain"
        case .encodingFailed: "Failed to encode Keychain payload"
        case .decodingFailed: "Failed to decode Keychain payload"
        case .accessControlCreationFailed: "Failed to create biometric Keychain access control"
        }
    }
}

public enum KeychainProtection: Equatable, Sendable {
    case standardAfterFirstUnlock
    case biometryCurrentSetAfterFirstUnlock
}

public protocol KeychainBackend: Sendable {
    func read(service: String, account: String) throws -> Data?
    func write(_ data: Data, service: String, account: String, protection: KeychainProtection) throws
    func delete(service: String, account: String) throws
    func deleteAll(service: String) throws
}

public final class SecurityKeychainBackend: KeychainBackend, Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "SecurityKeychainBackend"
    )

    public init() {}

    #if canImport(LocalAuthentication)
    private struct CachedAuthContext: @unchecked Sendable {
        let context: LAContext
        let expiresAt: Date
    }

    private static let cachedAuth = Mutex<CachedAuthContext?>(nil)

    /// Caches a recently evaluated `LAContext` briefly so immediately following Keychain
    /// reads on `.biometryCurrentSet` items reuse the same unlock without double-prompting.
    public static func storeAuthenticatedContext(_ context: LAContext, ttl: TimeInterval = 10) {
        cachedAuth.withLock { box in
            box = CachedAuthContext(context: context, expiresAt: Date().addingTimeInterval(ttl))
        }
    }

    public static func clearAuthenticatedContext() {
        cachedAuth.withLock { $0 = nil }
    }

    private static func currentAuthenticatedContext() -> LAContext? {
        cachedAuth.withLock { box in
            guard let entry = box else { return nil }
            if entry.expiresAt > Date() {
                return entry.context
            }
            box = nil
            return nil
        }
    }
    #endif

    public func read(service: String, account: String) throws -> Data? {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        #if canImport(LocalAuthentication)
        if let authContext = Self.currentAuthenticatedContext() {
            query[kSecUseAuthenticationContext] = authContext
        }
        #endif

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            Self.logger.error("Keychain read failed with OSStatus \(status, privacy: .public)")
            throw KeychainError.unexpectedStatus(status)
        }
        return result as? Data
    }

    public func write(
        _ data: Data,
        service: String,
        account: String,
        protection: KeychainProtection
    ) throws {
        // Delete first so accessibility/biometry flags cannot conflict with an older item.
        try delete(service: service, account: account)

        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecValueData: data,
        ]

        switch protection {
        case .standardAfterFirstUnlock:
            query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        case .biometryCurrentSetAfterFirstUnlock:
            var cfError: Unmanaged<CFError>?
            guard let accessControl = SecAccessControlCreateWithFlags(
                nil,
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                .biometryCurrentSet,
                &cfError
            ) else {
                Self.logger.error("Failed to create biometryCurrentSet access control")
                throw KeychainError.accessControlCreationFailed
            }
            query[kSecAttrAccessControl] = accessControl
        }

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            Self.logger.error("Keychain write failed with OSStatus \(status, privacy: .public)")
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func delete(service: String, account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            Self.logger.error("Keychain delete failed with OSStatus \(status, privacy: .public)")
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func deleteAll(service: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            Self.logger.error("Keychain deleteAll failed with OSStatus \(status, privacy: .public)")
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

public final class MemoryKeychainBackend: KeychainBackend, Sendable {
    private struct ItemKey: Hashable, Sendable {
        let service: String
        let account: String
    }

    private struct StoredEntry: Sendable {
        let data: Data
        let protection: KeychainProtection
    }

    private let entries = Mutex<[ItemKey: StoredEntry]>([:])

    public init() {}

    public func read(service: String, account: String) throws -> Data? {
        let key = ItemKey(service: service, account: account)
        return entries.withLock { $0[key]?.data }
    }

    public func write(
        _ data: Data,
        service: String,
        account: String,
        protection: KeychainProtection
    ) throws {
        let key = ItemKey(service: service, account: account)
        entries.withLock { storage in
            storage[key] = StoredEntry(data: data, protection: protection)
        }
    }

    public func delete(service: String, account: String) throws {
        let key = ItemKey(service: service, account: account)
        entries.withLock { storage in
            _ = storage.removeValue(forKey: key)
        }
    }

    public func deleteAll(service: String) throws {
        entries.withLock { storage in
            let keysToRemove = storage.keys.filter { $0.service == service }
            for key in keysToRemove {
                storage.removeValue(forKey: key)
            }
        }
    }

    public func storedProtection(service: String, account: String) -> KeychainProtection? {
        let key = ItemKey(service: service, account: account)
        return entries.withLock { $0[key]?.protection }
    }
}

public struct KeychainStore: Sendable {
    public let service: String
    public let protection: KeychainProtection
    private let backend: any KeychainBackend

    public init(
        backend: any KeychainBackend = SecurityKeychainBackend(),
        service: String,
        protection: KeychainProtection = .standardAfterFirstUnlock
    ) {
        self.backend = backend
        self.service = service
        self.protection = protection
    }

    public func readData(forKey key: String) throws -> Data? {
        try backend.read(service: service, account: key)
    }

    public func writeData(_ data: Data, forKey key: String) throws {
        try backend.write(data, service: service, account: key, protection: protection)
    }

    public func readString(forKey key: String) throws -> String? {
        guard let data = try readData(forKey: key) else { return nil }
        guard let text = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidUTF8Data
        }
        return text
    }

    public func writeString(_ value: String, forKey key: String) throws {
        try writeData(Data(value.utf8), forKey: key)
    }

    public func readCodable<Value: Decodable>(_ type: Value.Type, forKey key: String) throws -> Value? {
        guard let data = try readData(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw KeychainError.decodingFailed
        }
    }

    public func writeCodable<Value: Encodable>(_ value: Value, forKey key: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data: Data
        do {
            data = try encoder.encode(value)
        } catch {
            throw KeychainError.encodingFailed
        }
        try writeData(data, forKey: key)
    }

    public func delete(forKey key: String) throws {
        try backend.delete(service: service, account: key)
    }

    public func clearService() throws {
        try backend.deleteAll(service: service)
    }
}
