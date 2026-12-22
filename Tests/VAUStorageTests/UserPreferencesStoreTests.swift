import Foundation
import Testing
import VAUCore
import VAUStorage

@Suite("UserPreferencesStore")
struct UserPreferencesStoreTests {
    @Test func defaultsAndUpdatesThemeLanguageRemindersScheduleAndInboxReadState() async {
        let suite = "vau.prefs.test.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let store = UserPreferencesStore(suiteName: suite)
        let initial = await store.loadSnapshot()
        #expect(initial.themePreference == .obsidian)
        #expect(initial.language == .vi)
        #expect(initial.isDemoModeEnabled == false)
        #expect(initial.reminderLeadMinutes == 30)
        #expect(initial.fallbackBellSchedule == .defaultVAU)

        await store.setThemePreference(.daylight)
        await store.setLanguage(.en)
        await store.setDemoModeEnabled(true)
        await store.setOnboardingCompleted(true)
        await store.setStudyReminders(enabled: true, leadMinutes: 48)

        let customSlot = PeriodClockSlot(period: 1, startHour: 7, startMinute: 15, endHour: 8, endMinute: 5)
        await store.saveFallbackBellSchedule(PeriodClockSchedule.defaultVAU.updatingSlot(customSlot))
        await store.markNewsAsRead("news-1")
        await store.markAllNewsAsRead(["news-2", "news-3"])

        let updated = await store.loadSnapshot()
        #expect(updated.themePreference == .daylight)
        #expect(updated.language == .en)
        #expect(updated.isDemoModeEnabled == true)
        #expect(updated.hasCompletedOnboarding == true)
        // 48 snaps to nearest supported lead minute (60 vs 30 -> 60).
        #expect(updated.reminderLeadMinutes == 60)
        #expect(updated.fallbackBellSchedule.slot(for: 1) == customSlot)
        #expect(await store.unreadCount(in: ["news-1", "news-2", "news-4"]) == 1)

        await store.resetAll()
        let reset = await store.loadSnapshot()
        #expect(reset.themePreference == .obsidian)
        #expect(reset.readNewsIDs.isEmpty)
        #expect(reset.fallbackBellSchedule == .defaultVAU)
    }
}
