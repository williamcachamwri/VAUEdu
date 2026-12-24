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
    private let pdfDiskCache: LibraryPDFDiskCache?
    private let includeSystemCaches: Bool
    let platformBridge: (any PlatformBridge)?
    public let fallbackIdentity: StudentIdentity?

    private let onThemeChanged: ((AppThemePreference) -> Void)?
    private let onLanguageChanged: ((AppLanguage) -> Void)?
    private let onToggleBiometric: ((Bool) async throws -> Bool)?
    private let onSignOut: (() async -> Void)?
    private let onRemindersChanged: ((Bool, Int) async -> Void)?
    private let onLMSRemindersChanged: ((Bool, [Int]) async -> Void)?

    public private(set) var summaryEnvelope: CacheEnvelope<StudentSummaryProfile>?
    public private(set) var fullProfileEnvelope: CacheEnvelope<StudentFullProfile>?
    public private(set) var avatarData: Data?
    public private(set) var preferences: UserPreferencesSnapshot = UserPreferencesSnapshot()
    public private(set) var biometricAvailable: Bool = false
    public private(set) var biometricKind: BiometricKind = .none
    public private(set) var biometricEnabled: Bool = false
    public private(set) var cacheSizeBytes: Int64 = 0
    public private(set) var isLoading: Bool = false
    public private(set) var isClearingCache: Bool = false
    public private(set) var hasLoadedOnce: Bool = false
    public private(set) var errorMessage: String?
    public var statusMessage: String?

    private var inFlightLoadTask: Task<Void, Never>?

    public init(
        repository: any StudentDataRepository,
        preferencesStore: UserPreferencesStore = UserPreferencesStore(),
        cacheStore: LocalCacheStore? = nil,
        pdfDiskCache: LibraryPDFDiskCache? = nil,
        includeSystemCaches: Bool = false,
        platformBridge: (any PlatformBridge)? = nil,
        fallbackIdentity: StudentIdentity? = nil,
        initialBiometricEnabled: Bool = false,
        onThemeChanged: ((AppThemePreference) -> Void)? = nil,
        onLanguageChanged: ((AppLanguage) -> Void)? = nil,
        onToggleBiometric: ((Bool) async throws -> Bool)? = nil,
        onSignOut: (() async -> Void)? = nil,
        onRemindersChanged: ((Bool, Int) async -> Void)? = nil,
        onLMSRemindersChanged: ((Bool, [Int]) async -> Void)? = nil
    ) {
        self.repository = repository
        self.preferencesStore = preferencesStore
        self.cacheStore = cacheStore
        self.pdfDiskCache = pdfDiskCache
        self.includeSystemCaches = includeSystemCaches
        self.platformBridge = platformBridge
        self.fallbackIdentity = fallbackIdentity
        self.biometricEnabled = initialBiometricEnabled
        self.onThemeChanged = onThemeChanged
        self.onLanguageChanged = onLanguageChanged
        self.onToggleBiometric = onToggleBiometric
        self.onSignOut = onSignOut
        self.onRemindersChanged = onRemindersChanged
        self.onLMSRemindersChanged = onLMSRemindersChanged
    }

    public var summary: StudentSummaryProfile? {
        summaryEnvelope?.value ?? fullProfileEnvelope?.value.summary
    }

    public var fullProfile: StudentFullProfile? {
        fullProfileEnvelope?.value
    }

    public var displayName: String? {
        if let name = summary?.fullName.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if let name = fallbackIdentity?.fullName.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return nil
    }

    public var displayStudentCode: String? {
        if let code = summary?.trimmedStudentCode, !code.isEmpty {
            return code
        }
        if let code = fallbackIdentity?.studentCode.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
            return code
        }
        return nil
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

    public func loadIfNeeded() async {
        if hasLoadedOnce && summary != nil {
            return
        }
        await runCoalescedLoad(includeBiometricCheck: true)
    }

    public func load() async {
        await runCoalescedLoad(includeBiometricCheck: true)
    }

    public func refresh() async {
        await runCoalescedLoad(includeBiometricCheck: false)
    }

    public func syncPreferences() async {
        preferences = await preferencesStore.loadSnapshot()
    }

    public func refreshCacheSize() async {
        cacheSizeBytes = await computeTotalCacheBytes()
    }

    private func runCoalescedLoad(includeBiometricCheck: Bool) async {
        if let existing = inFlightLoadTask {
            await existing.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.inFlightLoadTask = nil }

            self.preferences = await self.preferencesStore.loadSnapshot()
            await self.hydrateFromCacheIfNeeded()

            if includeBiometricCheck, let platformBridge = self.platformBridge {
                self.biometricAvailable = await platformBridge.isBiometricAuthenticationAvailable()
                self.biometricKind = await platformBridge.biometricKind()
            }
            await self.fetchProfiles()
            self.hasLoadedOnce = true

            self.cacheSizeBytes = await self.computeTotalCacheBytes()
        }

        inFlightLoadTask = task
        await task.value
    }

    private func hydrateFromCacheIfNeeded() async {
        guard let cacheStore else { return }
        if summaryEnvelope == nil,
           let cachedSummary = await cacheStore.load(StudentSummaryProfile.self, forKey: "profile.summary")
        {
            summaryEnvelope = cachedSummary
        }
        if fullProfileEnvelope == nil,
           let cachedFull = await cacheStore.load(StudentFullProfile.self, forKey: "profile.full")
        {
            fullProfileEnvelope = cachedFull
        }
        if avatarData == nil {
            if let cachedAvatar = await cacheStore.load(String.self, forKey: "profile.avatar"),
               let decoded = Data(base64Encoded: cachedAvatar.value),
               !decoded.isEmpty
            {
                avatarData = decoded
            } else if let embedded = Self.decodeBase64Avatar(summary?.avatarBase64) {
                avatarData = embedded
            }
        }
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

    public func setLMSDeadlineReminders(enabled: Bool, leadMinutes: [Int]? = nil) async {
        let resolvedLeads = LMSDeadlineReminderConfig.normalizedLeads(
            leadMinutes ?? preferences.lmsDeadlineLeadMinutes
        )
        preferences.lmsDeadlineRemindersEnabled = enabled
        preferences.lmsDeadlineLeadMinutes = resolvedLeads
        await preferencesStore.setLMSDeadlineReminders(enabled: enabled, leadMinutes: resolvedLeads)
        if (!enabled || resolvedLeads.isEmpty), let platformBridge {
            await platformBridge.cancelAllLMSDeadlineReminders()
        }
        await onLMSRemindersChanged?(enabled, resolvedLeads)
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

    public func clearCache() async {
        guard !isClearingCache else { return }
        isClearingCache = true
        defer { isClearingCache = false }

        do {
            if let cacheStore {
                try await cacheStore.clearAll()
            }
            if let pdfDiskCache {
                try await pdfDiskCache.clearAll()
            }
            if includeSystemCaches {
                BookCoverImageCache.shared.clearAll()
                URLCache.shared.removeAllCachedResponses()
                await Task.detached(priority: .utility) {
                    Self.clearSystemCacheDirectories()
                }.value
            }
            cacheSizeBytes = await computeTotalCacheBytes()
            statusMessage = L10n.string("common.clear_cache", language: preferences.language)
        } catch {
            Self.logger.error("Failed to clear offline cache: \(error.localizedDescription, privacy: .public)")
            errorMessage = error.localizedDescription
        }
    }

    private func computeTotalCacheBytes() async -> Int64 {
        let localStore = cacheStore
        let pdfStore = pdfDiskCache
        let includeSystem = includeSystemCaches

        if !includeSystem {
            var total: Int64 = 0
            if let localStore {
                total += await localStore.approximateDiskSizeBytes()
            }
            if let pdfStore {
                total += await pdfStore.approximateDiskSizeBytes()
            }
            return total
        }

        var localDir: String?
        if let localStore {
            localDir = await localStore.directoryURL.standardizedFileURL.path
        }
        var pdfDir: String?
        if let pdfStore {
            pdfDir = await pdfStore.directoryURL.standardizedFileURL.path
        }

        return await Task.detached(priority: .utility) {
            let fm = FileManager.default
            var total: Int64 = 0
            var countedRoots: [String] = []

            if let cachesURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let path = cachesURL.standardizedFileURL.path
                total += LibraryPDFDiskCache.recursiveDirectorySizeBytes(at: cachesURL, fileManager: fm)
                countedRoots.append(path)
            }

            let tempURL = fm.temporaryDirectory
            let tempPath = tempURL.standardizedFileURL.path
            if !countedRoots.contains(where: { tempPath == $0 || tempPath.hasPrefix($0 + "/") }) {
                total += LibraryPDFDiskCache.recursiveDirectorySizeBytes(at: tempURL, fileManager: fm)
                countedRoots.append(tempPath)
            }

            for extraPath in [localDir, pdfDir].compactMap({ $0 }) {
                if !countedRoots.contains(where: { extraPath == $0 || extraPath.hasPrefix($0 + "/") }) {
                    total += LibraryPDFDiskCache.recursiveDirectorySizeBytes(
                        at: URL(filePath: extraPath, directoryHint: .isDirectory),
                        fileManager: fm
                    )
                    countedRoots.append(extraPath)
                }
            }
            return total
        }.value
    }

    private nonisolated static func clearSystemCacheDirectories() {
        let fm = FileManager.default
        if let cachesURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
           let items = try? fm.contentsOfDirectory(at: cachesURL, includingPropertiesForKeys: nil)
        {
            for item in items {
                let name = item.lastPathComponent
                // Let URLCache.removeAllCachedResponses() manage its own open SQLite DB files.
                if name == "com.vinhkhang.vau.edu.book-covers" || name == "com.vinhkhang.vau.edu" {
                    continue
                }
                try? fm.removeItem(at: item)
            }
        }

        if let tempItems = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil) {
            for item in tempItems {
                try? fm.removeItem(at: item)
            }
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
        let hadExistingProfile = summary != nil || fullProfile != nil
        if !hadExistingProfile {
            isLoading = true
        }
        errorMessage = nil
        defer { isLoading = false }

        let repository = self.repository
        var firstError: Error?

        let summaryTask = Task { @MainActor [weak self] () -> Error? in
            guard let self else { return nil }
            do {
                let loadedSummary = try await repository.fetchSummaryProfile()
                self.summaryEnvelope = loadedSummary
                if self.avatarData == nil,
                   let embedded = Self.decodeBase64Avatar(loadedSummary.value.avatarBase64)
                {
                    self.avatarData = embedded
                }
                return nil
            } catch {
                Self.logger.error("Failed to load summary profile: \(error.localizedDescription, privacy: .public)")
                return error
            }
        }

        let fullTask = Task { @MainActor [weak self] () -> Error? in
            guard let self else { return nil }
            do {
                let loadedFull = try await repository.fetchFullProfile()
                self.fullProfileEnvelope = loadedFull
                if self.avatarData == nil,
                   let embedded = Self.decodeBase64Avatar(loadedFull.value.summary.avatarBase64)
                {
                    self.avatarData = embedded
                }
                return nil
            } catch {
                Self.logger.error("Failed to load full profile: \(error.localizedDescription, privacy: .public)")
                return error
            }
        }

        let avatarTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let loadedAvatar = await self.fetchAvatarSafely(), !loadedAvatar.isEmpty {
                self.avatarData = loadedAvatar
            } else if self.avatarData == nil,
                      let embedded = Self.decodeBase64Avatar(self.summary?.avatarBase64)
            {
                self.avatarData = embedded
            }
        }

        if let summaryError = await summaryTask.value {
            firstError = summaryError
        }
        if let fullError = await fullTask.value, firstError == nil {
            firstError = fullError
        }
        await avatarTask.value

        if summary == nil && fullProfile == nil, let firstError {
            errorMessage = firstError.localizedDescription
        }
    }

    private func fetchAvatarSafely() async -> Data? {
        try? await repository.fetchAvatarData()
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
