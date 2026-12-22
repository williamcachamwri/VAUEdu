import Foundation
import Testing
@testable import VAUFeatures

@MainActor
@Suite("Live agenda progress")
struct AgendaProgressTests {
    @Test func progressIsVisibleOnlyDuringClass() {
        let start = Date(timeIntervalSince1970: 1_000)
        let interval = DateInterval(start: start, duration: 90 * 60)
        #expect(ScheduleEntryCard.liveProgress(in: interval, at: start.addingTimeInterval(-1)) == nil)
        #expect(ScheduleEntryCard.liveProgress(in: interval, at: start) == 0)
        #expect(ScheduleEntryCard.liveProgress(in: interval, at: start.addingTimeInterval(45 * 60)) == 0.5)
        #expect(ScheduleEntryCard.liveProgress(in: interval, at: interval.end) == nil)
    }

    @Test func missingOrEmptyClockRangeHasNoProgress() {
        let now = Date()
        #expect(ScheduleEntryCard.liveProgress(in: nil, at: now) == nil)
        #expect(ScheduleEntryCard.liveProgress(in: DateInterval(start: now, duration: 0), at: now) == nil)
    }
}
