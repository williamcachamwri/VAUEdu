import Foundation
import Testing
import VAUCore

@Suite("LibraryModels")
struct LibraryModelsTests {
    @Test func readSessionValidatesNativeWireContractAndClampsDuration() {
        let valid = LibraryReadSession(
            bookID: "book/42",
            sessionID: "sess-1",
            viewMode: "native",
            filePath: "/api/mobile/books/book%2F42/file"
        )
        #expect(valid.isValidNativeSession)

        let mismatchedPath = LibraryReadSession(
            bookID: "book/42",
            sessionID: "sess-1",
            viewMode: "native",
            filePath: "https://evil.example.com/file.pdf"
        )
        #expect(!mismatchedPath.isValidNativeSession)

        let wrongMode = LibraryReadSession(
            bookID: "book-1",
            sessionID: "sess-1",
            viewMode: "web",
            filePath: "/api/mobile/books/book-1/file"
        )
        #expect(!wrongMode.isValidNativeSession)

        #expect(LibraryReadSession.clampedDurationSeconds(-10) == 0)
        #expect(LibraryReadSession.clampedDurationSeconds(420) == 420)
        #expect(LibraryReadSession.clampedDurationSeconds(100_000) == 86_400)
    }

    @Test func readingProgressClampsPageWithinBounds() {
        let book = LibraryBook(id: "b1", title: "Khí động lực học cơ bản", pageCount: 200)

        let clampedHigh = ReadingProgress(book: book, currentPage: 250, totalPages: 200, isSaved: true)
        #expect(clampedHigh.currentPage == 200)
        #expect(clampedHigh.progressFraction == 1.0)

        let clampedLow = ReadingProgress(book: book, currentPage: 0, totalPages: 200)
        #expect(clampedLow.currentPage == 1)
        #expect(abs(clampedLow.progressFraction - 0.005) < 0.0001)

        #expect(ReaderTheme.allCases == [.light, .paper, .obsidianDark])
    }
}
