import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("DemoStudentRepository")
struct DemoStudentRepositoryTests {
    @Test func supportsInteractiveComplaintsTuitionUpdatesNewsSearchAndPDFReader() async throws {
        let referenceDate = Date(timeIntervalSince1970: 1_797_926_400)
        let repo = DemoStudentRepository(referenceDate: referenceDate)

        // Attendance complaint mutation persists inside DemoStudentRepository.
        let complaint = try await repo.submitAttendanceComplaint(
            recordID: "att-2",
            content: "Em vao lop muon do ket xe"
        )
        #expect(complaint.recordID == "att-2")
        let updatedHistory = try await repo.fetchAttendanceHistory()
        #expect(updatedHistory.value.records.first(where: { $0.id == "att-2" })?.complaint?.id == complaint.id)

        // Tuition extension mutation updates course section and aggregate counts.
        let beforeTuition = try await repo.fetchTuitionOverview(studentCode: DemoFixtures.studentCode, semesterID: 20261)
        let extendedBefore = beforeTuition.value.extendedCourseSectionCount
        let targetDate = referenceDate.addingTimeInterval(86_400 * 15)
        let updateResult = try await repo.updateTuitionExtensions(
            studentCode: DemoFixtures.studentCode,
            items: [
                TuitionExtensionUpdateItem(
                    courseSectionCode: "010100421402",
                    tuitionExtensionDate: targetDate,
                    reasonText: "Cho ho tro gia dinh"
                )
            ]
        )
        #expect(updateResult.isSuccess)
        #expect(updateResult.updatedCount == 1)

        let afterTuition = try await repo.fetchTuitionOverview(studentCode: DemoFixtures.studentCode, semesterID: 20261)
        #expect(afterTuition.value.extendedCourseSectionCount == extendedBefore + 1)

        // News search and pagination.
        let newsSearch = try await repo.fetchNewsPage(pageNumber: 1, pageSize: 5, categoryID: nil, search: "hoc bong")
        #expect(!newsSearch.value.items.isEmpty)

        // Library catalog search + session + valid PDF header.
        let books = try await repo.fetchLibraryBooks(page: 1, pageSize: 12, search: "Swift")
        let firstBook = try #require(books.value.items.first)
        let session = try await repo.startLibraryReadSession(bookID: firstBook.id)
        #expect(session.isValidNativeSession)

        let pdfData = try await repo.fetchLibraryPDFData(bookID: firstBook.id, session: session)
        #expect(pdfData.starts(with: Data("%PDF-1.4".utf8)))
        let ended = try await repo.endLibraryReadSession(bookID: firstBook.id, sessionID: session.sessionID, durationSeconds: 95)
        #expect(ended == true)
    }
}
