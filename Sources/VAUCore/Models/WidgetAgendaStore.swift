import Foundation

// MARK: - Runtime Entitlement & Shared Container Resolution (Re-sign Safe)

/// Parsed entitlements extracted from `embedded.mobileprovision` at runtime.
public struct WidgetProvisioningEntitlements: Equatable, Sendable {
    public let teamIdentifier: String?
    public let applicationIdentifierPrefix: String?
    public let applicationGroups: [String]
    public let keychainAccessGroups: [String]

    public init(
        teamIdentifier: String? = nil,
        applicationIdentifierPrefix: String? = nil,
        applicationGroups: [String] = [],
        keychainAccessGroups: [String] = []
    ) {
        self.teamIdentifier = teamIdentifier
        self.applicationIdentifierPrefix = applicationIdentifierPrefix
        self.applicationGroups = applicationGroups
        self.keychainAccessGroups = keychainAccessGroups
    }
}

/// Resolved shared channels between the main app and its widget extension,
/// derived from the **live runtime** signature instead of stale build-time `Info.plist` values.
public struct WidgetSharedAccessPlan: Equatable, Sendable {
    public let hostBundleIdentifier: String
    public let runtimeTeamPrefix: String?
    public let appGroupIdentifiers: [String]
    public let keychainAccessGroups: [String]

    public init(
        hostBundleIdentifier: String,
        runtimeTeamPrefix: String?,
        appGroupIdentifiers: [String],
        keychainAccessGroups: [String]
    ) {
        self.hostBundleIdentifier = hostBundleIdentifier
        self.runtimeTeamPrefix = runtimeTeamPrefix
        self.appGroupIdentifiers = appGroupIdentifiers
        self.keychainAccessGroups = keychainAccessGroups
    }
}

public enum WidgetSharedAccessResolver: Sendable {
    public static let legacyBaseBundleID = "com.vinhkhang.vau.edu"
    public static let sharedAgendaSuffix = "agenda"

    /// Extracts the XML plist embedded inside a CMS-signed `embedded.mobileprovision` blob.
    public static func parseMobileProvision(_ data: Data) -> WidgetProvisioningEntitlements? {
        let startMarker = Data("<plist".utf8)
        let endMarker = Data("</plist>".utf8)
        guard let startRange = data.range(of: startMarker),
              let endRange = data.range(of: endMarker, in: startRange.lowerBound..<data.endIndex)
        else {
            return nil
        }

        let plistData = data[startRange.lowerBound..<endRange.upperBound]
        guard let root = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            return nil
        }

        let entitlements = root["Entitlements"] as? [String: Any] ?? [:]

        let topAppPrefixes = root["ApplicationIdentifierPrefix"] as? [String] ?? []
        let topTeamIDs = root["TeamIdentifier"] as? [String] ?? []
        let entTeamID = entitlements["com.apple.developer.team-identifier"] as? String
        let entAppID = entitlements["application-identifier"] as? String

        let rawPrefix: String? = topAppPrefixes.first(where: { !$0.isEmpty })
            ?? entAppID.flatMap { Self.extractTeamPrefix(from: $0) }
            ?? entTeamID
            ?? topTeamIDs.first(where: { !$0.isEmpty })

        let normalizedPrefix = rawPrefix.flatMap(Self.normalizeTeamPrefix)
        let teamID = entTeamID
            ?? topTeamIDs.first(where: { !$0.isEmpty })
            ?? normalizedPrefix.map { String($0.dropLast()) }

        let appGroups = (entitlements["com.apple.security.application-groups"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("*") }

        let kcGroups = (entitlements["keychain-access-groups"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return WidgetProvisioningEntitlements(
            teamIdentifier: teamID,
            applicationIdentifierPrefix: normalizedPrefix,
            applicationGroups: appGroups,
            keychainAccessGroups: kcGroups
        )
    }

    /// Resolves the shared host app bundle identifier identically from both the main app
    /// (e.g. `com.custom.vauedu`) and its widget extension (`com.custom.vauedu.schedule`).
    public static func hostBundleIdentifier(
        bundleIdentifier: String?,
        isExtension: Bool
    ) -> String {
        let trimmed = (bundleIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return legacyBaseBundleID }
        guard isExtension else { return trimmed }
        var parts = trimmed.split(separator: ".").map(String.init)
        if parts.count >= 2 {
            parts.removeLast()
            return parts.joined(separator: ".")
        }
        return trimmed
    }

    public static func resolvePlan(
        bundleIdentifier: String?,
        isExtension: Bool,
        infoPlistAgendaGroup: String?,
        provisioning: WidgetProvisioningEntitlements?,
        probedDefaultKeychainGroup: String? = nil
    ) -> WidgetSharedAccessPlan {
        let hostID = hostBundleIdentifier(bundleIdentifier: bundleIdentifier, isExtension: isExtension)
        let ownBundleID = (bundleIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // Runtime team prefix strictly takes precedence over build-time Info.plist so re-signed IPAs work.
        let runtimePrefix: String? = provisioning?.applicationIdentifierPrefix
            ?? provisioning?.teamIdentifier.flatMap(Self.normalizeTeamPrefix)
            ?? provisioning?.keychainAccessGroups.compactMap(Self.extractTeamPrefix).first
            ?? probedDefaultKeychainGroup.flatMap(Self.extractTeamPrefix)
            ?? infoPlistAgendaGroup.flatMap(Self.extractTeamPrefix)

        // 1. App Group containers (handles AltStore / SideStore / Sideloadly / ESign / Feather / App Store).
        var appGroups: [String] = []
        func appendAppGroup(_ id: String) {
            let clean = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !clean.contains("*"), !appGroups.contains(clean) else { return }
            appGroups.append(clean)
        }
        if let provisionedGroups = provisioning?.applicationGroups {
            for group in provisionedGroups {
                appendAppGroup(group)
            }
        }
        appendAppGroup("group.\(hostID)")
        appendAppGroup("group.\(legacyBaseBundleID)")

        // 2. Shared Keychain Access Groups (handles Xcode Personal Team, Paid Dev, Enterprise, and Web `zsign` signers).
        // IMPORTANT: On iOS, `securityd` matches `kSecAttrAccessGroup` by EXACT string equality against the
        // binary's Mach-O `keychain-access-groups` entitlement — NOT by glob expansion!
        // Web signers (`zsign` / ESign / Feather / Signulous / KravaSign / Enterprise) write the literal
        // string `"<TEAM>.*"` into BOTH the app's and widget's Mach-O `keychain-access-groups`, so BOTH
        // binaries share the literal group `"<TEAM>.*"`. We must preserve literal wildcard entries and NEVER
        // fall back to the app's private `application-identifier` (`"<TEAM>.<hostID>"`), which the widget cannot read.
        var kcGroups: [String] = []
        func appendKCGroup(_ id: String) {
            let clean = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !clean.contains("$"), !kcGroups.contains(clean) else { return }
            kcGroups.append(clean)
        }

        let provisionedKC = provisioning?.keychainAccessGroups ?? []

        // First: explicit shared `.agenda` groups from provisioning profile.
        for group in provisionedKC where !group.contains("*") && group.hasSuffix(".\(sharedAgendaSuffix)") {
            appendKCGroup(group)
        }

        if let prefix = runtimePrefix {
            // Explicit `.agenda` groups matching Xcode builds (`Agenda.entitlements`) or signers that rewrite prefixes.
            appendKCGroup("\(prefix)\(hostID).\(sharedAgendaSuffix)")
            appendKCGroup("\(prefix)\(legacyBaseBundleID).\(sharedAgendaSuffix)")
            // Literal wildcard group (`"<TEAM>.*"`) written into both Mach-O binaries by `zsign` / web IPA signers!
            appendKCGroup("\(prefix)*")
        }

        // Preserve any wildcard or shared entry directly reported by `embedded.mobileprovision`.
        for group in provisionedKC {
            if let prefix = runtimePrefix, !ownBundleID.isEmpty, group == "\(prefix)\(ownBundleID)" {
                continue
            }
            if let prefix = runtimePrefix, group == "\(prefix)\(hostID)" {
                continue
            }
            appendKCGroup(group)
        }

        // If `securityd` itself reported a wildcard default access group (e.g. `"NEWTEAM.*"`), include it too.
        if let probed = probedDefaultKeychainGroup?.trimmingCharacters(in: .whitespacesAndNewlines),
           !probed.isEmpty,
           probed.contains("*") || probed.hasSuffix(".\(sharedAgendaSuffix)")
        {
            appendKCGroup(probed)
        }

        if let legacy = infoPlistAgendaGroup {
            appendKCGroup(legacy)
        }

        return WidgetSharedAccessPlan(
            hostBundleIdentifier: hostID,
            runtimeTeamPrefix: runtimePrefix,
            appGroupIdentifiers: appGroups,
            keychainAccessGroups: kcGroups
        )
    }

    public static func extractTeamPrefix(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dot = trimmed.firstIndex(of: ".") else { return nil }
        let prefix = String(trimmed[..<dot])
        guard !prefix.isEmpty, !prefix.contains("$") else { return nil }
        return "\(prefix)."
    }

    private static func normalizeTeamPrefix(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$") else { return nil }
        if trimmed.hasSuffix(".") {
            return trimmed
        }
        if let extracted = extractTeamPrefix(from: trimmed) {
            return extracted
        }
        return "\(trimmed)."
    }
}

#if os(iOS)
import Security
import os

/// Shares the weekly schedule between the main app and `VAUScheduleWidget` across
/// both direct Xcode builds and re-signed `.ipa` installations (wildcard Keychain
/// access groups and/or injected App Group containers).
public actor WidgetAgendaStore {
    public static let shared = WidgetAgendaStore()

    private static let fileName = "widget-agenda-v1.json"
    private static let logger = Logger(subsystem: "com.vinhkhang.vau.edu", category: "WidgetAgenda")

    private static let resolvedPlan: WidgetSharedAccessPlan = {
        let bundle = Bundle.main
        let isExtension = bundle.bundleURL.pathExtension.lowercased() == "appex"
            || bundle.object(forInfoDictionaryKey: "NSExtension") != nil
        let infoGroup = bundle.object(forInfoDictionaryKey: "VAUAgendaGroup") as? String

        let provisioning: WidgetProvisioningEntitlements? = {
            guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
                  let data = try? Data(contentsOf: url)
            else { return nil }
            return WidgetSharedAccessResolver.parseMobileProvision(data)
        }()

        // Always probe `securityd` for the actual runtime Mach-O default access group (e.g. `"NEWTEAM.*"` on web signers).
        let probedKCGroup = probeDefaultKeychainAccessGroup()

        let plan = WidgetSharedAccessResolver.resolvePlan(
            bundleIdentifier: bundle.bundleIdentifier,
            isExtension: isExtension,
            infoPlistAgendaGroup: infoGroup,
            provisioning: provisioning,
            probedDefaultKeychainGroup: probedKCGroup
        )
        logger.notice(
            "Widget access plan host=\(plan.hostBundleIdentifier, privacy: .public) team=\(plan.runtimeTeamPrefix ?? "nil", privacy: .public) probed=\(probedKCGroup ?? "nil", privacy: .public) appGroups=\(plan.appGroupIdentifiers.count, privacy: .public) kcGroups=\(plan.keychainAccessGroups, privacy: .public)"
        )
        return plan
    }()

    nonisolated private static func probeDefaultKeychainAccessGroup() -> String? {
        let service = "vau.agenda.teamprobe"
        let account = "probe"
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        var readQuery = baseQuery
        readQuery[kSecReturnAttributes as String] = true
        readQuery[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        var status = SecItemCopyMatching(readQuery as CFDictionary, &item)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = Data("1".utf8)
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            _ = SecItemAdd(addQuery as CFDictionary, nil)
            status = SecItemCopyMatching(readQuery as CFDictionary, &item)
        }
        guard status == errSecSuccess,
              let attrs = item as? [String: Any],
              let group = attrs[kSecAttrAccessGroup as String] as? String
        else {
            return nil
        }
        return group
    }

    nonisolated private static func keychainQuery(for group: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: WidgetAgenda.kind,
            kSecAttrAccount as String: "week-v1",
            kSecAttrAccessGroup as String: group,
        ]
    }

    nonisolated private static func appGroupFileURLs() -> [URL] {
        let fm = FileManager.default
        return resolvedPlan.appGroupIdentifiers.compactMap { groupID in
            fm.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
                .appendingPathComponent(fileName)
        }
    }

    nonisolated public func load() -> WidgetAgenda? {
        var candidates: [WidgetAgenda] = []

        // 1. Check accessible App Group containers first (fast file read; supports AltStore/Sideloadly/ESign/App Store).
        for fileURL in Self.appGroupFileURLs() {
            if let data = try? Data(contentsOf: fileURL),
               let agenda = try? JSONDecoder().decode(WidgetAgenda.self, from: data)
            {
                candidates.append(agenda)
                break
            }
        }

        // 2. Check shared Keychain access groups (supports Xcode Personal Team & wildcard re-signed IPAs).
        for group in Self.resolvedPlan.keychainAccessGroups {
            var query = Self.keychainQuery(for: group)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecSuccess,
               let data = result as? Data,
               let agenda = try? JSONDecoder().decode(WidgetAgenda.self, from: data)
            {
                candidates.append(agenda)
                break
            }
        }

        return candidates.max(by: { $0.expiresAt < $1.expiresAt })
    }

    public func replace(with agenda: WidgetAgenda?) -> Bool {
        guard let agenda else {
            var clearedAny = false
            let fm = FileManager.default
            for fileURL in Self.appGroupFileURLs() where fm.fileExists(atPath: fileURL.path) {
                if (try? fm.removeItem(at: fileURL)) != nil {
                    clearedAny = true
                }
            }
            for group in Self.resolvedPlan.keychainAccessGroups {
                let status = SecItemDelete(Self.keychainQuery(for: group) as CFDictionary)
                if status == errSecSuccess {
                    clearedAny = true
                }
            }
            return clearedAny
        }

        guard let data = try? JSONEncoder().encode(agenda) else { return false }
        let existing = load()
        var wroteAny = false

        // Write to every accessible App Group container so extensions using App Groups read it immediately.
        for fileURL in Self.appGroupFileURLs() {
            do {
                try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                wroteAny = true
            } catch {
                Self.logger.error("App Group widget write failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        // Write to EVERY entitled shared Keychain Access Group (do not break early, so both `.agenda`
        // and literal `"<TEAM>.*"` are populated whenever entitled).
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var lastKCError: OSStatus?
        for group in Self.resolvedPlan.keychainAccessGroups {
            let query = Self.keychainQuery(for: group)
            var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil)
            }
            if status == errSecSuccess {
                wroteAny = true
            } else {
                lastKCError = status
            }
        }

        guard wroteAny else {
            if let lastKCError {
                Self.logger.error("Cannot save widget data across any shared channel (last OSStatus \(lastKCError))")
            }
            return false
        }

        return existing != agenda
    }
}
#endif
