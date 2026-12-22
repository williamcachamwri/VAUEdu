import Foundation
import Testing
import VAUStorage

@Test func profileReminderIsScopedAndSurvivesRelaunch() async {
    let suite = UUID().uuidString
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let start = Date(timeIntervalSince1970: 1000)
    await UserPreferencesStore(suiteName: suite).snoozeProfileReminder(for: "a", now: start)
    let next = UserPreferencesStore(suiteName: suite)
    #expect(await next.profileReminderDue(for: "b", now: start))
    #expect(await !next.profileReminderDue(for: "a", now: start.addingTimeInterval(3599)))
    #expect(await next.profileReminderDue(for: "a", now: start.addingTimeInterval(3600)))
}
