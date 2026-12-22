import Foundation
import Testing
import VAUCore

@Suite("TuitionModels")
struct TuitionModelsTests {
    @Test func resolvesAllSixTuitionStatusStates() {
        let now = Date(timeIntervalSince1970: 1_766_400_000)
        let future = now.addingTimeInterval(86_400 * 10)
        let past = now.addingTimeInterval(-86_400 * 2)

        let paid = TuitionSectionItem(
            id: "1",
            courseSectionCode: "01",
            subjectCode: "IT101",
            subjectName: "Nhập môn lập trình",
            isPaid: true
        )
        #expect(paid.status(asOf: now) == .paid)
        #expect(!paid.canEditExtension(asOf: now))

        let extActive = TuitionSectionItem(
            id: "2",
            courseSectionCode: "02",
            subjectCode: "IT102",
            subjectName: "Hệ điều hành",
            isPaid: false,
            hasTuitionExtension: true,
            tuitionExtensionDate: future,
            tuitionExtensionDeadline: future
        )
        #expect(extActive.status(asOf: now) == .extensionActive)
        #expect(extActive.canEditExtension(asOf: now))

        let extExpired = TuitionSectionItem(
            id: "3",
            courseSectionCode: "03",
            subjectCode: "IT103",
            subjectName: "Mạng máy tính",
            isPaid: false,
            hasTuitionExtension: true,
            tuitionExtensionDate: past,
            tuitionExtensionDeadline: past
        )
        #expect(extExpired.status(asOf: now) == .extensionExpired)
        #expect(!extExpired.canEditExtension(asOf: now))

        let payActive = TuitionSectionItem(
            id: "4",
            courseSectionCode: "04",
            subjectCode: "IT104",
            subjectName: "Cơ sở dữ liệu",
            isPaid: false,
            tuitionPaymentDeadline: future
        )
        #expect(payActive.status(asOf: now) == .paymentActive)

        let payExpired = TuitionSectionItem(
            id: "5",
            courseSectionCode: "05",
            subjectCode: "IT105",
            subjectName: "Kỹ thuật phần mềm",
            isPaid: false,
            tuitionPaymentDeadline: past
        )
        #expect(payExpired.status(asOf: now) == .paymentExpired)

        let noDeadline = TuitionSectionItem(
            id: "6",
            courseSectionCode: "06",
            subjectCode: "IT106",
            subjectName: "Đồ án cơ sở",
            isPaid: false
        )
        #expect(noDeadline.status(asOf: now) == .noDeadline)
    }

    @Test func formatsExtensionDateInVietnamOffset() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let date = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 16, minute: 30, second: 0)))

        let update = TuitionExtensionUpdateItem(
            courseSectionCode: "010100123401",
            tuitionExtensionDate: date,
            reasonText: "Chờ học bổng"
        )
        #expect(update.formattedSchoolISO8601Date() == "2026-12-31T23:30:00+07:00")
    }
}
