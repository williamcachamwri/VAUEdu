import Foundation
import Observation
import os
import VAUCore
import VAUStorage

@Observable
public final class ProfileStore {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "ProfileStore"
    )

    private let repository: any StudentDataRepository
    private let preferencesStore: UserPreferencesStore
    private let cacheStore: LocalCacheStore?
    private let platformBridge: (any PlatformBridge)?

    private let onThemeChanged: ((AppThemePreference) -> Void)?
    private let onLanguageChanged: ((AppLanguage) -> Void)?
    private let onToggleBiometric: ((Bool) async throws -> Bool)?
    private let onToggleDemoMode: ((Bool) async -> Void)?
    private let onSignOut: (() async -> Void)?
    private let onRemindersChanged: ((Bool, Int) async -> Void)?

    public private(set) var summaryEnvelope: CacheEnvelope<StudentSummaryProfile>?
    public private(set) var fullProfileEnvelope: CacheEnvelope<StudentFullProfile>?
    public private(set) var avatarData: Data?
    public private(set) var preferences: UserPreferencesSnapshot = UserPreferencesSnapshot()
    public private(set) var biometricAvailable: Bool = false
    public private(set) var biometricEnabled: Bool = false
    public private(set) var cacheSizeBytes: Int64 = 0
    public private(set) var isLoading: Bool = false
    public private(set) var isClearingCache: Bool = false
    public private(set) var errorMessage: String?
    public var statusMessage: String?

    public init(
        repository: any StudentDataRepository,
        preferencesStore: UserPreferencesStore = UserPreferencesStore(),
        cacheStore: LocalCacheStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        initialBiometricEnabled: Bool = false,
        onThemeChanged: ((AppThemePreference) -> Void)? = nil,
        onLanguageChanged: ((AppLanguage) -> Void)? = nil,
        onToggleBiometric: ((Bool) async throws -> Bool)? = nil,
        onToggleDemoMode: ((Bool) async -> Void)? = nil,
        onSignOut: (() async -> Void)? = nil,
        onRemindersChanged: ((Bool, Int) async -> Void)? = nil
    ) {
        self.repository = repository
        self.preferencesStore = preferencesStore
        self.cacheStore = cacheStore
        self.platformBridge = platformBridge
        self.biometricEnabled = initialBiometricEnabled
        self.onThemeChanged = onThemeChanged
        self.onLanguageChanged = onLanguageChanged
        self.onToggleBiometric = onToggleBiometric
        self.onToggleDemoMode = onToggleDemoMode
        self.onSignOut = onSignOut
        self.onRemindersChanged = onRemindersChanged
    }

    public var summary: StudentSummaryProfile? {
        summaryEnvelope?.value ?? fullProfileEnvelope?.value.summary
    }

    public var fullProfile: StudentFullProfile? {
        fullProfileEnvelope?.value
    }

    public var isDemoMode: Bool {
        preferences.isDemoModeEnabled
    }

    public var language: AppLanguage {
        preferences.language
    }

    public var themePreference: AppThemePreference {
        preferences.themePreference
    }

    public var appVersionDisplay: String {
        let version = platformBridge?.appVersionString ?? "1.0.9"
        let build = platformBridge?.appBuildNumber ?? "31"
        return L10n.string(
            "common.app_version",
            language: preferences.language,
            arguments: ["version": version, "build": build]
        )
    }

    public var formattedCacheSize: String {
        ByteCountFormatter.string(fromByteCount: max(0, cacheSizeBytes), countStyle: .file)
    }

    public func load() async {
        preferences = await preferencesStore.loadSnapshot()
        if let platformBridge {
            biometricAvailable = await platformBridge.isBiometricAuthenticationAvailable()
        }
        if let cacheStore {
            cacheSizeBytes = await cacheStore.approximateDiskSizeBytes()
        }
        await fetchProfiles()
    }

    public func refresh() async {
        preferences = await preferencesStore.loadSnapshot()
        if let cacheStore {
            cacheSizeBytes = await cacheStore.approximateDiskSizeBytes()
        }
        await fetchProfiles()
    }

    public func setTheme(_ preference: AppThemePreference) async {
        preferences.themePreference = preference
        await preferencesStore.setThemePreference(preference)
        onThemeChanged?(preference)
    }

    public func setLanguage(_ language: AppLanguage) async {
        preferences.language = language
        await preferencesStore.setLanguage(language)
        onLanguageChanged?(language)
    }

    public func setBiometricEnabled(_ enabled: Bool) async {
        guard biometricAvailable || !enabled else { return }
        if let onToggleBiometric {
            do {
                biometricEnabled = try await onToggleBiometric(enabled)
                errorMessage = nil
            } catch {
                Self.logger.warning("Biometric toggle failed: \(error.localizedDescription, privacy: .public)")
                errorMessage = error.localizedDescription
            }
        } else {
            biometricEnabled = enabled
        }
    }

    public func setStudyReminders(enabled: Bool, leadMinutes: Int? = nil) async {
        let resolvedLead = UserPreferencesSnapshot.normalizedLeadMinutes(
            leadMinutes ?? preferences.reminderLeadMinutes
        )
        preferences.studyRemindersEnabled = enabled
        preferences.reminderLeadMinutes = resolvedLead
        await preferencesStore.setStudyReminders(enabled: enabled, leadMinutes: resolvedLead)
        if !enabled, let platformBridge {
            await platformBridge.cancelAllStudyReminders()
        }
        await onRemindersChanged?(enabled, resolvedLead)
    }

    public func updateBellSlot(_ slot: PeriodClockSlot) async {
        let updated = preferences.fallbackBellSchedule.updatingSlot(slot)
        preferences.fallbackBellSchedule = updated
        await preferencesStore.saveFallbackBellSchedule(updated)
    }

    public func resetBellSchedule() async {
        preferences.fallbackBellSchedule = .defaultVAU
        await preferencesStore.resetFallbackBellSchedule()
    }

    public func switchDemoMode(_ demo: Bool) async {
        preferences.isDemoModeEnabled = demo
        await preferencesStore.setDemoModeEnabled(demo)
        await onToggleDemoMode?(demo)
    }

    public func clearCache() async {
        guard !isClearingCache else { return }
        isClearingCache = true
        defer { isClearingCache = false }

        do {
            if let cacheStore {
                try await cacheStore.clearAll()
                cacheSizeBytes = await cacheStore.approximateDiskSizeBytes()
            } else {
                cacheSizeBytes = 0
            }
            statusMessage = L10n.string("common.clear_cache", language: preferences.language)
        } catch {
            Self.logger.error("Failed to clear offline cache: \(error.localizedDescription, privacy: .public)")
            errorMessage = error.localizedDescription
        }
    }

    public func signOut() async {
        if let platformBridge {
            await platformBridge.cancelAllStudyReminders()
        }
        await onSignOut?()
    }

    public func copyText(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await platformBridge?.copyToClipboard(trimmed)
        await platformBridge?.triggerHaptic(.lightImpact)
        statusMessage = L10n.string("common.copied", language: preferences.language)
    }

    private func fetchProfiles() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let summaryOutcome = capture { try await repository.fetchSummaryProfile() }
        async let fullOutcome = capture { try await repository.fetchFullProfile() }
        async let avatarTask = fetchAvatarSafely()

        let summaryResult = await summaryOutcome
        let fullResult = await fullOutcome
        let loadedAvatar = await avatarTask

        var firstError: Error?

        switch summaryResult {
        case let .success(loadedSummary):
            summaryEnvelope = loadedSummary
        case let .failure(error):
            firstError = error
            Self.logger.error("Failed to load summary profile: \(error.localizedDescription, privacy: .public)")
        }

        switch fullResult {
        case let .success(loadedFull):
            fullProfileEnvelope = loadedFull
        case let .failure(error):
            if firstError == nil { firstError = error }
            Self.logger.error("Failed to load full profile: \(error.localizedDescription, privacy: .public)")
        }

        if let loadedAvatar, !loadedAvatar.isEmpty {
            avatarData = loadedAvatar
        } else if let embedded = Self.decodeBase64Avatar(summary?.avatarBase64) {
            avatarData = embedded
        }

        if summary == nil && fullProfile == nil, let firstError {
            errorMessage = firstError.localizedDescription
        }
    }

    private func fetchAvatarSafely() async -> Data? {
        try? await repository.fetchAvatarData()
    }

    private func capture<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async -> Result<Value, Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    private static func decodeBase64Avatar(_ raw: String?) -> Data? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let payload: String
        if let commaIndex = trimmed.firstIndex(of: ","), trimmed.lowercased().hasPrefix("data:") {
            payload = String(trimmed[trimmed.index(after: commaIndex)...])
        } else {
            payload = trimmed
        }
        return Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
    }
}
