#if os(iOS)
import Foundation
import Security
import os

/// A separate keychain group shared only by the app and its schedule extension.
public actor WidgetAgendaStore {
    public static let shared = WidgetAgendaStore()
    private let logger = Logger(subsystem: "com.vinhkhang.vau.edu", category: "WidgetAgenda")

    nonisolated private var query: [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "VAUAgendaGroup") as? String,
              !group.isEmpty else { return nil }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: WidgetAgenda.kind,
            kSecAttrAccount as String: "week-v1",
            kSecAttrAccessGroup as String: group
        ]
    }

    nonisolated public func load() -> WidgetAgenda? {
        guard var query else { return nil }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetAgenda.self, from: data)
    }

    public func replace(with agenda: WidgetAgenda?) -> Bool {
        guard let query else { return false }
        guard let agenda else {
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                logger.error("Cannot clear widget data: \(status)")
            }
            return status != errSecItemNotFound
        }
        guard load() != agenda, let data = try? JSONEncoder().encode(agenda) else { return false }
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil)
        }
        if status != errSecSuccess { logger.error("Cannot save widget data: \(status)") }
        return status == errSecSuccess
    }
}
#endif
