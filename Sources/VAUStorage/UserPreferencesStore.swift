import Foundation
import os
import VAUCore

public struct UserPreferencesSnapshot: Codable, Equatable, Sendable {
    public var themePreference: AppThemePreference
    public var language: AppLanguage
    public var hasCompletedOnboarding: Bool
    public var studyRemindersEnabled: Bool
    public var reminderLeadMinutes: Int
    public var lmsDeadlineRemindersEnabled: Bool
    public var lmsDeadlineLeadMinutes: [Int]
    public var strictDeviceSecurityEnabled: Bool
    public var fallbackBellSchedule: PeriodClockSchedule
    public var readNewsIDs: Set<String>
    public var lmsDeadlineReminders: [String: LMSDeadlineReminderConfig]

    public init(
        themePreference: AppThemePreference = .obsidian,
        language: AppLanguage = .vi,
        hasCompletedOnboarding: Bool = false,
        studyRemindersEnabled: Bool = true,
        reminderLeadMinutes: Int = 30,
        lmsDeadlineRemindersEnabled: Bool = true,
        lmsDeadlineLeadMinutes: [Int] = [1440],
        strictDeviceSecurityEnabled: Bool = false,
        fallbackBellSchedule: PeriodClockSchedule = .defaultVAU,
        readNewsIDs: Set<String> = [],
        lmsDeadlineReminders: [String: LMSDeadlineReminderConfig] = [:]
    ) {
        self.themePreference = themePreference
        self.language = language
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.studyRemindersEnabled = studyRemindersEnabled
        self.reminderLeadMinutes = Self.normalizedLeadMinutes(reminderLeadMinutes)
        self.lmsDeadlineRemindersEnabled = lmsDeadlineRemindersEnabled
        self.lmsDeadlineLeadMinutes = LMSDeadlineReminderConfig.normalizedLeads(lmsDeadlineLeadMinutes)
        self.strictDeviceSecurityEnabled = strictDeviceSecurityEnabled
        self.fallbackBellSchedule = fallbackBellSchedule
        self.readNewsIDs = readNewsIDs
        self.lmsDeadlineReminders = lmsDeadlineReminders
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
        static let legacyDemoMode = "vau.pref.demo_mode"
        static let onboardingCompleted = "vau.pref.onboarding_completed"
        static let remindersEnabled = "vau.pref.reminders_enabled"
        static let reminderLeadMinutes = "vau.pref.reminder_lead_minutes"
        static let lmsRemindersEnabled = "vau.pref.lms_deadline_reminders_enabled"
        static let lmsReminderLeadMinutes = "vau.pref.lms_deadline_lead_minutes"
        static let strictDeviceSecurity = "vau.pref.strict_device_security"
        static let fallbackBellSchedule = "vau.pref.fallback_bell_schedule"
        static let readNewsIDs = "vau.pref.read_news_ids"
        static let lmsDeadlineReminders = "vau.pref.lms_deadline_reminders"
        static let knownLMSActivityPrefix = "vau.pref.known_lms_activities."
        static let knownExamOpenPrefix = "vau.pref.known_exam_open_periods."
        static let knownExamStatusPrefix = "vau.pref.known_exam_statuses."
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
        defaults.removeObject(forKey: Key.legacyDemoMode)
        let theme = defaults.string(forKey: Key.themePreference)
            .flatMap(AppThemePreference.init(rawValue:)) ?? .obsidian
        let language = defaults.string(forKey: Key.language)
            .flatMap(AppLanguage.init(rawValue:)) ?? .vi
        let onboardingDone = defaults.bool(forKey: Key.onboardingCompleted)
        let remindersEnabled = defaults.object(forKey: Key.remindersEnabled) as? Bool ?? true
        let rawLead = defaults.object(forKey: Key.reminderLeadMinutes) as? Int ?? 30
        let lmsRemindersEnabled = defaults.object(forKey: Key.lmsRemindersEnabled) as? Bool ?? remindersEnabled
        let rawLMSLeads = (defaults.array(forKey: Key.lmsReminderLeadMinutes) as? [Int]) ?? [1440]
        let strictSecurity = defaults.bool(forKey: Key.strictDeviceSecurity)
        let bellSchedule = loadFallbackBellSchedule()
        let readNewsIDs = Set(defaults.stringArray(forKey: Key.readNewsIDs) ?? [])
        let lmsReminders = loadLMSDeadlineReminders()

        return UserPreferencesSnapshot(
            themePreference: theme,
            language: language,
            hasCompletedOnboarding: onboardingDone,
            studyRemindersEnabled: remindersEnabled,
            reminderLeadMinutes: rawLead,
            lmsDeadlineRemindersEnabled: lmsRemindersEnabled,
            lmsDeadlineLeadMinutes: rawLMSLeads,
            strictDeviceSecurityEnabled: strictSecurity,
            fallbackBellSchedule: bellSchedule,
            readNewsIDs: readNewsIDs,
            lmsDeadlineReminders: lmsReminders
        )
    }

    public func setThemePreference(_ preference: AppThemePreference) {
        defaults.set(preference.rawValue, forKey: Key.themePreference)
    }

    public func setLanguage(_ language: AppLanguage) {
        defaults.set(language.rawValue, forKey: Key.language)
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

    public func setLMSDeadlineReminders(enabled: Bool, leadMinutes: [Int]? = nil) {
        defaults.set(enabled, forKey: Key.lmsRemindersEnabled)
        if let leadMinutes {
            let normalized = LMSDeadlineReminderConfig.normalizedLeads(leadMinutes)
            defaults.set(normalized, forKey: Key.lmsReminderLeadMinutes)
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

    public func loadLMSDeadlineReminders() -> [String: LMSDeadlineReminderConfig] {
        guard let data = defaults.data(forKey: Key.lmsDeadlineReminders) else {
            return [:]
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: LMSDeadlineReminderConfig].self, from: data)) ?? [:]
    }

    public func saveLMSDeadlineReminderConfig(_ config: LMSDeadlineReminderConfig?, for deadlineID: String) {
        let trimmed = deadlineID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var map = loadLMSDeadlineReminders()
        if let config, !config.isEmpty {
            map[trimmed] = config
        } else {
            map.removeValue(forKey: trimmed)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(map) {
            defaults.set(data, forKey: Key.lmsDeadlineReminders)
        }
    }

    public func clearLMSDeadlineReminders() {
        defaults.removeObject(forKey: Key.lmsDeadlineReminders)
    }

    /// Returns `nil` if the account has never been seeded (preventing first-login notification spam).
    public func loadKnownLMSActivityIDs(forUserID userID: Int) -> Set<String>? {
        guard userID > 0 else { return nil }
        guard let stored = defaults.stringArray(forKey: "\(Key.knownLMSActivityPrefix)\(userID)") else {
            return nil
        }
        return Set(stored)
    }

    public func saveKnownLMSActivityIDs(_ ids: Set<String>, forUserID userID: Int) {
        guard userID > 0 else { return }
        defaults.set(Array(ids).sorted(), forKey: "\(Key.knownLMSActivityPrefix)\(userID)")
    }

    public func loadKnownExamOpenPeriodIDs(forAccount account: String) -> Set<String>? {
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        guard let stored = defaults.stringArray(forKey: "\(Key.knownExamOpenPrefix)\(trimmed)") else {
            return nil
        }
        return Set(stored)
    }

    public func saveKnownExamOpenPeriodIDs(_ ids: Set<String>, forAccount account: String) {
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return }
        defaults.set(Array(ids).sorted(), forKey: "\(Key.knownExamOpenPrefix)\(trimmed)")
    }

    public func loadKnownExamStatuses(forAccount account: String) -> [String: String]? {
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        return defaults.dictionary(forKey: "\(Key.knownExamStatusPrefix)\(trimmed)") as? [String: String]
    }

    public func saveKnownExamStatuses(_ statuses: [String: String], forAccount account: String) {
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return }
        defaults.set(statuses, forKey: "\(Key.knownExamStatusPrefix)\(trimmed)")
    }

    public func clearReadNewsHistory() {
        defaults.removeObject(forKey: Key.readNewsIDs)
    }

    public func resetAll() {
        let keys = [
            Key.themePreference,
            Key.language,
            Key.legacyDemoMode,
            Key.onboardingCompleted,
            Key.remindersEnabled,
            Key.reminderLeadMinutes,
            Key.lmsRemindersEnabled,
            Key.lmsReminderLeadMinutes,
            Key.strictDeviceSecurity,
            Key.fallbackBellSchedule,
            Key.readNewsIDs,
            Key.lmsDeadlineReminders,
        ]
        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }
}
