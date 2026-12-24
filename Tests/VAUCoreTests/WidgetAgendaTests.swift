import Foundation
import Testing
import VAUCore

@Suite("Widget schedule")
struct WidgetAgendaTests {
    let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        return value
    }()

    func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func lesson(_ day: Int, _ hour: Int, exam: Bool = false) -> ScheduleEntry {
        ScheduleEntry(id: "private-value", kind: exam ? .exam(.init(seatNumber: "private-value")) : .lesson,
                      courseCode: "private-value", subjectName: "Aerodynamics", roomCode: "A101",
                      date: date(day, 0), startPeriod: 1, endPeriod: 2, startTimeText: "\(hour):00",
                      endTimeText: "\(hour + 1):00", lecturerName: "private-value")
    }

    @Test func timelineHandlesMidnightAndConsecutiveLessons() {
        let now = date(22, 8)
        let agenda = WidgetAgenda(entries: [lesson(23, 10), lesson(22, 10), lesson(22, 9)],
                                  bells: .defaultVAU, language: .vi, date: now, calendar: calendar)
        #expect(agenda.refreshDates(from: now, calendar: calendar) == [
            now, date(22, 9), date(22, 10), date(22, 11), date(23, 0), date(23, 10), date(23, 11), date(28, 0)
        ])
        #expect(agenda.remaining(at: date(22, 10)).first?.start == date(22, 10))
        #expect(agenda.remaining(at: date(23, 11)).isEmpty)
    }

    @Test func expiresOnMondayAndOmitsUnneededFields() throws {
        let agenda = WidgetAgenda(entries: [lesson(21, 9), lesson(27, 12, exam: true), lesson(28, 9)],
                                  bells: .defaultVAU, language: .en, date: date(22, 9), calendar: calendar)
        #expect(agenda.classes.count == 1)
        #expect(agenda.classes.first?.isExam == true)
        #expect(agenda.expiresAt == date(28, 0))
        #expect(agenda.remaining(at: date(28, 0)).isEmpty)
        let data = try JSONEncoder().encode(agenda)
        #expect(!String(decoding: data, as: UTF8.self).contains("private-value"))
        #expect(try JSONDecoder().decode(WidgetAgenda.self, from: data) == agenda)
    }

    @Test func normalizesCongHoaPrefixedRoomCodesForWidgetDisplay() {
        let now = date(24, 8)
        let chgEntry = ScheduleEntry(
            id: "chg-1",
            kind: .lesson,
            courseCode: "0101",
            subjectName: "Kiến trúc máy tính",
            roomCode: "CHG505",
            date: date(24, 0),
            startPeriod: 6,
            endPeriod: 9,
            startTimeText: "12:00",
            endTimeText: "15:35"
        )
        let agenda = WidgetAgenda(entries: [chgEntry], bells: .defaultVAU, language: .vi, date: now, calendar: calendar)
        #expect(agenda.classes.first?.room == "G505")
    }
}
