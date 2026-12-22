import VAUCore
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

@MainActor
@Suite("Schedule day index")
struct ScheduleDayIndexTests {
    @Test func groupsLocalDaysAndOrdersTiedExamsFirst() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23)))
        func session(_ id: String, _ offset: TimeInterval, _ period: Int, exam: Bool = false) -> ScheduleEntry {
            ScheduleEntry(id: id, kind: exam ? .exam(ExamMetadata()) : .lesson, courseCode: id,
                          subjectName: id, date: start.addingTimeInterval(offset),
                          startPeriod: period, endPeriod: period + 1)
        }
        let days = ScheduleStore.index([
            session("late", 86399, 9), session("a", 0, 1), session("exam", 60, 1, exam: true),
            session("next", 86400, 1), session("before", -1, 1, exam: true)
        ], calendar: calendar)
        #expect(days.count == 3)
        let day = try #require(days[start])
        #expect(day.entries.map(\.id) == ["exam", "a", "late"])
        #expect(day.hasLesson && day.hasExam)
        #expect(days[start.addingTimeInterval(-86400)]?.hasLesson == false)
        #expect(days[start.addingTimeInterval(86400)]?.hasExam == false)
        #expect(ScheduleStore.index([], calendar: calendar).isEmpty)
    }
}
