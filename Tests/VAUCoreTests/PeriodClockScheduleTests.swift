import Foundation
import Testing
import VAUCore

@Suite("PeriodClockSchedule")
struct PeriodClockScheduleTests {
    @Test(arguments: [
        (6, 1), (7, 1), (8, 2), (9, 3), (12, 6), (15, 9), (16, 10), (17, 11), (20, 11),
    ])
    func mapsExamHoursUsingObservedFallbackRule(hour: Int, expectedPeriod: Int) {
        #expect(PeriodClockSchedule.examPeriod(forHour: hour) == expectedPeriod)
    }

    @Test func prefersExplicitAPIClockTimesOverFallbackTable() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))

        let entryWithExplicit = ScheduleEntry(
            id: "s1",
            kind: .lesson,
            courseCode: "IT01",
            subjectName: "Cơ sở dữ liệu",
            date: day,
            startPeriod: 1,
            endPeriod: 3,
            startTimeText: "07:15:00",
            endTimeText: "09:45:00"
        )
        let entryFallback = ScheduleEntry(
            id: "s2",
            kind: .lesson,
            courseCode: "IT02",
            subjectName: "Hệ điều hành",
            date: day,
            startPeriod: 1,
            endPeriod: 3
        )

        let schedule = PeriodClockSchedule.defaultVAU
        #expect(schedule.formattedTimeRange(for: entryWithExplicit) == "07:15 - 09:45")
        #expect(schedule.formattedTimeRange(for: entryFallback) == "07:00 - 09:40")

        let custom = schedule.updatingSlot(
            PeriodClockSlot(period: 1, startHour: 6, startMinute: 45, endHour: 7, endMinute: 35)
        )
        #expect(custom.formattedTimeRange(for: entryFallback) == "06:45 - 09:40")
    }

    @Test func liveClassStatusTracksUpcomingOngoingAndFinishedStates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))

        let morning = ScheduleEntry(
            id: "m1",
            kind: .lesson,
            courseCode: "IT01",
            subjectName: "Mạng máy tính",
            roomCode: "A303",
            date: day,
            startPeriod: 1,
            endPeriod: 3,
            startTimeText: "07:00",
            endTimeText: "09:40"
        )
        let afternoon = ScheduleEntry(
            id: "a1",
            kind: .lesson,
            courseCode: "IT02",
            subjectName: "Trí tuệ nhân tạo",
            roomCode: "G506",
            date: day,
            startPeriod: 6,
            endPeriod: 8,
            startTimeText: "13:00",
            endTimeText: "15:30"
        )
        let entries = [afternoon, morning]

        let beforeFirst = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 6, minute: 30)))
        if case let .upcoming(entry, _, remaining) = LiveClassStatus.evaluate(entries: entries, at: beforeFirst, calendar: calendar) {
            #expect(entry.id == "m1")
            #expect(remaining == 1800)
        } else {
            Issue.record("Expected upcoming morning class")
        }

        let duringFirst = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 8, minute: 40)))
        if case let .ongoing(entry, _, remaining) = LiveClassStatus.evaluate(entries: entries, at: duringFirst, calendar: calendar) {
            #expect(entry.id == "m1")
            #expect(remaining == 3600)
        } else {
            Issue.record("Expected ongoing morning class")
        }

        let afterAll = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 16, minute: 0)))
        if case let .finishedForDay(lastEntry) = LiveClassStatus.evaluate(entries: entries, at: afterAll, calendar: calendar) {
            #expect(lastEntry.id == "a1")
        } else {
            Issue.record("Expected finishedForDay after afternoon class")
        }

        let otherDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 0)))
        #expect(LiveClassStatus.evaluate(entries: entries, at: otherDay, calendar: calendar) == .noClassesToday)
    }
}
