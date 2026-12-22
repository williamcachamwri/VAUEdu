import Foundation
import Testing
import VAUCore

@Suite("DemoFixtures")
struct DemoFixturesTests {
    @Test func profileMatchesExpectedDemoStudentAndValidQR() {
        #expect(DemoFixtures.summaryProfile.fullName == "Nguyễn Minh Khang")
        #expect(DemoFixtures.summaryProfile.studentCode == "2254810128")
        #expect(DemoFixtures.summaryProfile.hasValidQRCode)
        #expect(DemoFixtures.fullProfile.familyRelations.count == 3)
        #expect(DemoFixtures.sessionContext.mode.isDemo)
    }

    @Test func scheduleIncludesTodayClassesAndExamsAtG506AndF100() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let reference = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 6, minute: 0)))

        let allEntries = DemoFixtures.scheduleEntries(around: reference, calendar: calendar)
        let todayEntries = allEntries.filter { calendar.isDate($0.date, inSameDayAs: reference) }
        #expect(todayEntries.count >= 2)

        let exams = allEntries.filter(\.kind.isExam)
        #expect(exams.contains { $0.normalizedRoom?.canonicalCode == "G506" })

        let f100Exam = try #require(exams.first { $0.normalizedRoom?.canonicalCode == "F100" })
        #expect(f100Exam.normalizedRoom?.buildingID == "toaH")
        #expect(f100Exam.normalizedRoom?.floorIndex == 0)

        let reminders = DemoFixtures.studyReminders(around: reference, calendar: calendar)
        #expect(!reminders.isEmpty)
    }

    @Test func academicsAttendanceTuitionNewsAndLibraryArePopulated() {
        #expect(DemoFixtures.transcript.semesters.count == 4)
        #expect(DemoFixtures.transcript.totalCourseCount >= 18)
        #expect(DemoFixtures.transcript.semesters.allSatisfy { $0.conductScore != nil })

        let attendance = DemoFixtures.attendanceHistory()
        #expect(!attendance.records.isEmpty)
        #expect(attendance.records.contains { $0.complaint != nil })

        let tuition = DemoFixtures.tuitionOverview()
        #expect(tuition.courseSections.count == 6)

        #expect(DemoFixtures.newsCategories.count == 10)
        let articles = DemoFixtures.newsArticles()
        #expect(articles.count == 10)
        #expect(Set(articles.compactMap(\.categoryID)).count == 10)

        #expect(DemoFixtures.libraryBooks.count == 8)
        for book in DemoFixtures.libraryBooks {
            #expect(!DemoFixtures.libraryTOC(for: book.id).isEmpty)
        }
    }
}
