import Foundation
import Testing
import VAUCore

@Suite("AttendanceModels")
struct AttendanceModelsTests {
    @Test func attendanceStatsCalculatesRateAndLateMinutes() {
        let stats = AttendanceStats(
            presentCount: 16,
            lateCount: 2,
            excusedCount: 1,
            absentCount: 1,
            unmarkedCount: 2
        )
        #expect(stats.totalMarkedSessions == 20)
        #expect(stats.totalSessions == 22)
        #expect(abs(stats.attendanceRate - 0.90) < 0.0001)

        #expect(AttendanceStatus.late(seconds: 61).lateMinutes == 2)
        #expect(AttendanceStatus.late(seconds: 300).lateMinutes == 5)
        #expect(AttendanceStatus.present.lateMinutes == nil)
    }

    @Test func complaintValidationEnforcesCharacterBounds() {
        #expect(AttendanceComplaint.validatedContent("   \n ") == nil)
        #expect(AttendanceComplaint.validatedContent("  Em có mặt lúc 7h10  ") == "Em có mặt lúc 7h10")

        let maxAllowed = String(repeating: "a", count: 2000)
        #expect(AttendanceComplaint.validatedContent(maxAllowed)?.count == 2000)

        let tooLong = String(repeating: "a", count: 2001)
        #expect(AttendanceComplaint.validatedContent(tooLong) == nil)
    }

    @Test func temporalBucketsClassifyTodayThisWeekLastWeekAndOlder() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        calendar.firstWeekday = 2

        let wednesday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9)))
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 9)))
        let prevThursday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 9)))
        let lastMonth = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 9)))

        let makeRecord = { (id: String, date: Date) in
            AttendanceSessionRecord(
                id: id,
                courseSectionCode: "CS101",
                subjectName: "Cơ sở dữ liệu",
                sessionDate: date,
                status: .present
            )
        }

        #expect(makeRecord("1", wednesday).temporalBucket(relativeTo: wednesday, calendar: calendar) == .today)
        #expect(makeRecord("2", monday).temporalBucket(relativeTo: wednesday, calendar: calendar) == .thisWeek)
        #expect(makeRecord("3", prevThursday).temporalBucket(relativeTo: wednesday, calendar: calendar) == .lastWeek)
        #expect(makeRecord("4", lastMonth).temporalBucket(relativeTo: wednesday, calendar: calendar) == .older)
    }
}
