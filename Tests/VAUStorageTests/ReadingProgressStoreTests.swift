import Foundation
import Testing
import VAUCore
import VAUStorage

@Suite("ReadingProgressStore")
struct ReadingProgressStoreTests {
    @Test func encodesAccountKeyMatchingVauIpaNamespace() {
        #expect(
            ReadingProgressStore.storageKey(forAccountID: "sv/2254810128@vau")
                == "library.reading.sv%2F2254810128%40vau"
        )
    }

    @Test func persistsPagesSavedBooksThemeAndIsolatesAccounts() async {
        let suite = "vau.reading.test.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let store = ReadingProgressStore(suiteName: suite)
        let bookA = LibraryBook(
            id: "test-book-1",
            title: "Aerodynamics Fundamentals",
            author: "Test Author A",
            pageCount: 120
        )
        let bookB = LibraryBook(
            id: "test-book-2",
            title: "Avionics Systems",
            author: "Test Author B",
            pageCount: 96
        )
        let t1 = Date(timeIntervalSince1970: 1_760_000_100)
        let t2 = Date(timeIntervalSince1970: 1_760_000_200)

        _ = await store.updatePage(book: bookA, currentPage: 4, totalPages: 12, accountID: "acc-1", openedAt: t1)
        _ = await store.setSaved(true, book: bookA, accountID: "acc-1", now: t1)
        _ = await store.updatePage(book: bookB, currentPage: 2, totalPages: 10, accountID: "acc-1", openedAt: t2)
        await store.saveReaderTheme(.paper, forAccountID: "acc-1")

        let sorted = await store.continueReading(forAccountID: "acc-1")
        #expect(sorted.map(\.book.id) == [bookB.id, bookA.id])
        #expect(sorted[1].currentPage == 4)
        #expect(sorted[1].isSaved == true)
        #expect(await store.savedBookIDs(forAccountID: "acc-1") == [bookA.id])
        #expect(await store.loadReaderTheme(forAccountID: "acc-1") == .paper)

        // Separate account must not see acc-1 progress or theme.
        #expect(await store.loadAll(forAccountID: "acc-2").isEmpty)
        #expect(await store.loadReaderTheme(forAccountID: "acc-2") == .obsidianDark)

        await store.clear(forAccountID: "acc-1")
        #expect(await store.loadAll(forAccountID: "acc-1").isEmpty)
    }
}
