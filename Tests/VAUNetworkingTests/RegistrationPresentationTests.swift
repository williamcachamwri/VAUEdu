import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("Registration data for the curriculum and week view")
struct RegistrationPresentationTests {
    @Test func curriculumMarkersAreMetadata() throws {
        let html = """
        <tr class="row-head-hover"><td>Học kỳ 2</td></tr>
        <tr><td>1</td><td>Giáo dục thể chất
            <span> * </span></td><td>0101100018</td><td></td><td>1</td>
            <td>0</td><td>30</td><td>0</td><td></td><td></td></tr>
        """
        let course = try #require(SVStudentPortalParser.parseFrameworkProgram(html).semesters.first?.courses.first)
        #expect(course.name == "Giáo dục thể chất")
        #expect(!course.countsForGPA)
    }

    @Test func differentWeeksHaveDifferentRooms() throws {
        let html = """
        <table id="tbChiTietDKHP"><tbody>
        <tr><td>1</td><td>LT - Thứ 5 (Tiết 6 -> 9)</td><td></td><td>G505</td>
        <td>Dãy G</td><td></td><td></td><td>24/12/2026 - 21/01/2027</td></tr>
        <tr><td>2</td><td>LT - Thứ 5 (Tiết 6 -> 10)</td><td></td><td>Online84</td>
        <td>Online</td><td></td><td></td><td>18/02/2027 - 18/02/2027</td></tr>
        </tbody></table>
        """
        let slots = SVStudentPortalParser.parseScheduleSlots(html)
        #expect(slots.count == 2)
        #expect(slots.first?.startDate == "24/12/2026")
        #expect(slots.first?.endDate == "21/01/2027")
        #expect(slots.last?.startDate == "18/02/2027")
        let entries = slots.compactMap { $0.weeklyEntry(id: $0.id, classCode: "C1", title: "A") }
        let first = RegistrationWeek(containing: try #require(RegistrationWeek.date(from: "2026-12-24")))
        #expect(first.sessions(in: entries).map(\.roomName) == ["G505"])
        #expect(first.advanced(by: 4).sessions(in: entries).count == 1)
        #expect(first.advanced(by: 5).sessions(in: entries).isEmpty)
        #expect(first.advanced(by: 8).sessions(in: entries).map(\.visualKind) == [.online])
        #expect(entries.first?.startDate == "2026-12-24")
    }

    @Test func classSuffixIsNotPartOfTheCourseCode() throws {
        let html = """
        <table id="dkHocPhan"><tr onclick="SelectHocPhanDaDangKy(this)">
        <td></td><td>1</td><td>010110000708</td><td>Pháp luật về hàng không</td>
        <td></td><td>2</td><td></td><td></td><td></td><td></td><td></td><td></td><td></td></tr></table>
        """
        let enrollment = SVStudentPortalParser.parseEnrollmentSummary(html)
        #expect(enrollment.enrollment(for: "0101100007")?.classCode == "010110000708")
        #expect(enrollment.enrollment(for: "010110000") == nil)
        #expect(enrollment.enrollment(for: "0101100006") == nil)
    }

    @Test func conflictsBelongToTheWeekInWhichClassesMeet() throws {
        func entry(_ id: String, start: String, end: String, preview: Bool) -> WeeklyGridEntry {
            WeeklyGridEntry(id: id, courseClassCode: id, title: id, dayOfWeek: 2, sessionBand: .evening,
                            startPeriod: 11, endPeriod: 14, visualKind: .theory, startDate: start,
                            endDate: end, isPreview: preview)
        }
        let classes = [
            entry("A", start: "2026-12-28", end: "2027-01-04", preview: false),
            entry("B", start: "2027-01-04", end: "2027-01-11", preview: true),
        ]
        let sunday = try #require(RegistrationWeek.date(from: "2027-01-03"))
        let current = RegistrationWeek(containing: sunday)
        #expect(current.sessions(in: classes).map(\.hasConflict) == [false])
        let next = current.advanced(by: 1)
        #expect(RegistrationWeek.initial(for: classes, today: sunday) == next)
        #expect(next.sessions(in: classes).map(\.conflictsWithTitles) == [["B"], ["A"]])
        #expect(next.advanced(by: 1).sessions(in: classes).map(\.hasConflict) == [false])
    }
}
