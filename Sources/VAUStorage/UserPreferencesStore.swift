import Foundation
import os
import VAUCore

public struct UserPreferencesSnapshot: Codable, Equatable, Sendable {
    public var themePreference: AppThemePreference
    public var language: AppLanguage
    public var isDemoModeEnabled: Bool
    public var hasCompletedOnboarding: Bool
    public var studyRemindersEnabled: Bool
    public var reminderLeadMinutes: Int
    public var strictDeviceSecurityEnabled: Bool
    public var fallbackBellSchedule: PeriodClockSchedule
    public var readNewsIDs: Set<String>

    public init(
        themePreference: AppThemePreference = .obsidian,
        language: AppLanguage = .vi,
        isDemoModeEnabled: Bool = false,
        hasCompletedOnboarding: Bool = false,
        studyRemindersEnabled: Bool = true,
        reminderLeadMinutes: Int = 30,
        strictDeviceSecurityEnabled: Bool = false,
        fallbackBellSchedule: PeriodClockSchedule = .defaultVAU,
        readNewsIDs: Set<String> = []
    ) {
        self.themePreference = themePreference
        self.language = language
        self.isDemoModeEnabled = isDemoModeEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.studyRemindersEnabled = studyRemindersEnabled
        self.reminderLeadMinutes = Self.normalizedLeadMinutes(reminderLeadMinutes)
        self.strictDeviceSecurityEnabled = strictDeviceSecurityEnabled
        self.fallbackBellSchedule = fallbackBellSchedule
        self.readNewsIDs = readNewsIDs
    }

    public static func normalizedLeadMinutes(_ raw: Int) -> Int {
        if LocalStudyReminder.supportedLeadMinutes.contains(raw) {
            return raw
        }
        return LocalStudyReminder.supportedLeadMinutes.min(by: { abs($0 - raw) < abs($1 - raw) }) ?? 30
    }
}

public actor UserPreferencesStore {
    private enum Key {
        static let themePreference = "vau.pref.theme"
        static let language = "vau.pref.language"
        static let demoMode = "vau.pref.demo_mode"
        static let onboardingCompleted = "vau.pref.onboarding_completed"
        static let remindersEnabled = "vau.pref.reminders_enabled"
        static let reminderLeadMinutes = "vau.pref.reminder_lead_minutes"
        static let strictDeviceSecurity = "vau.pref.strict_device_security"
        static let fallbackBellSchedule = "vau.pref.fallback_bell_schedule"
        static let readNewsIDs = "vau.pref.read_news_ids"
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "UserPreferencesStore"
    )

    private let defaults: UserDefaults

    public init(suiteName: String? = nil) {
        self.defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    public func snoozeProfileReminder(for account: String, now: Date = .now) {
        guard !account.isEmpty else { return }
        defaults.set(now.addingTimeInterval(3600), forKey: "vau.profile.reminder.\(account)")
    }

    public func profileReminderDue(for account: String, now: Date = .now) -> Bool {
        let key = "vau.profile.reminder.\(account)"
        guard let until = defaults.object(forKey: key) as? Date else { return true }
        if now < until && until.timeIntervalSince(now) <= 3600 { return false }
        defaults.removeObject(forKey: key)
        return true
    }

    public func loadSnapshot() -> UserPreferencesSnapshot {
        let theme = defaults.string(forKey: Key.themePreference)
            .flatMap(AppThemePreference.init(rawValue:)) ?? .obsidian
        let language = defaults.string(forKey: Key.language)
            .flatMap(AppLanguage.init(rawValue:)) ?? .vi
        let isDemoMode = defaults.bool(forKey: Key.demoMode)
        let onboardingDone = defaults.bool(forKey: Key.onboardingCompleted)
        let remindersEnabled = defaults.object(forKey: Key.remindersEnabled) as? Bool ?? true
        let rawLead = defaults.object(forKey: Key.reminderLeadMinutes) as? Int ?? 30
        let strictSecurity = defaults.bool(forKey: Key.strictDeviceSecurity)
        let bellSchedule = loadFallbackBellSchedule()
        let readNewsIDs = Set(defaults.stringArray(forKey: Key.readNewsIDs) ?? [])

        return UserPreferencesSnapshot(
            themePreference: theme,
            language: language,
            isDemoModeEnabled: isDemoMode,
            hasCompletedOnboarding: onboardingDone,
            studyRemindersEnabled: remindersEnabled,
            reminderLeadMinutes: rawLead,
            strictDeviceSecurityEnabled: strictSecurity,
            fallbackBellSchedule: bellSchedule,
            readNewsIDs: readNewsIDs
        )
    }

    public func setThemePreference(_ preference: AppThemePreference) {
        defaults.set(preference.rawValue, forKey: Key.themePreference)
    }

    public func setLanguage(_ language: AppLanguage) {
        defaults.set(language.rawValue, forKey: Key.language)
    }

    public func setDemoModeEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.demoMode)
    }

    public func setOnboardingCompleted(_ completed: Bool) {
        defaults.set(completed, forKey: Key.onboardingCompleted)
    }

    public func setStudyReminders(enabled: Bool, leadMinutes: Int? = nil) {
        defaults.set(enabled, forKey: Key.remindersEnabled)
        if let leadMinutes {
            let normalized = UserPreferencesSnapshot.normalizedLeadMinutes(leadMinutes)
            defaults.set(normalized, forKey: Key.reminderLeadMinutes)
        }
    }

    public func setStrictDeviceSecurityEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.strictDeviceSecurity)
    }

    public func loadFallbackBellSchedule() -> PeriodClockSchedule {
        guard let data = defaults.data(forKey: Key.fallbackBellSchedule) else {
            return .defaultVAU
        }
        do {
            return try JSONDecoder().decode(PeriodClockSchedule.self, from: data)
        } catch {
            Self.logger.warning("Invalid saved bell schedule; falling back to defaultVAU")
            return .defaultVAU
        }
    }

    public func saveFallbackBellSchedule(_ schedule: PeriodClockSchedule) {
        do {
            let data = try JSONEncoder().encode(schedule)
            defaults.set(data, forKey: Key.fallbackBellSchedule)
        } catch {
            Self.logger.error("Failed to encode fallback bell schedule: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func resetFallbackBellSchedule() {
        defaults.removeObject(forKey: Key.fallbackBellSchedule)
    }

    public func markNewsAsRead(_ articleID: String) {
        let trimmed = articleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var current = Set(defaults.stringArray(forKey: Key.readNewsIDs) ?? [])
        current.insert(trimmed)
        defaults.set(Array(current).sorted(), forKey: Key.readNewsIDs)
    }

    public func markAllNewsAsRead(_ articleIDs: [String]) {
        var current = Set(defaults.stringArray(forKey: Key.readNewsIDs) ?? [])
        for id in articleIDs {
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                current.insert(trimmed)
            }
        }
        defaults.set(Array(current).sorted(), forKey: Key.readNewsIDs)
    }

    public func isNewsRead(_ articleID: String) -> Bool {
        let current = Set(defaults.stringArray(forKey: Key.readNewsIDs) ?? [])
        return current.contains(articleID)
    }

    public func unreadCount(in articleIDs: [String]) -> Int {
        let read = Set(defaults.stringArray(forKey: Key.readNewsIDs) ?? [])
        return articleIDs.reduce(into: 0) { count, id in
            if !read.contains(id) {
                count += 1
            }
        }
    }

    public func clearReadNewsHistory() {
        defaults.removeObject(forKey: Key.readNewsIDs)
    }

    public func resetAll() {
        let keys = [
            Key.themePreference,
            Key.language,
            Key.demoMode,
            Key.onboardingCompleted,
            Key.remindersEnabled,
            Key.reminderLeadMinutes,
            Key.strictDeviceSecurity,
            Key.fallbackBellSchedule,
            Key.readNewsIDs,
        ]
        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }
}
