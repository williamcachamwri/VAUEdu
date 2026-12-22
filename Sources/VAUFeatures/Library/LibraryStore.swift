import Foundation
import Observation
import os
import VAUCore
import VAUStorage

nonisolated public enum LibraryShelfTab: String, CaseIterable, Hashable, Sendable, Identifiable {
    case discover
    case myShelf

    public var id: String { rawValue }
}

nonisolated public enum LibraryCatalogState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(String)
}

nonisolated public struct ActiveLibraryReader: Equatable, Sendable, Identifiable {
    public var id: String { session.sessionID }

    public let book: LibraryBook
    public let session: LibraryReadSession
    public let pdfData: Data
    public let tocSource: LibraryTOCSource
    public let tocItems: [LibraryTOCItem]
    public var currentPage: Int
    public var totalPages: Int
    public let startedAt: Date

    public init(
        book: LibraryBook,
        session: LibraryReadSession,
        pdfData: Data,
        tocSource: LibraryTOCSource,
        tocItems: [LibraryTOCItem],
        currentPage: Int,
        totalPages: Int,
        startedAt: Date
    ) {
        self.book = book
        self.session = session
        self.pdfData = pdfData
        self.tocSource = tocSource
        self.tocItems = tocItems
        let safeTotal = max(1, totalPages)
        self.totalPages = safeTotal
        self.currentPage = min(max(1, currentPage), safeTotal)
        self.startedAt = startedAt
    }

    public var hasValidPDFHeader: Bool {
        pdfData.starts(with: Data("%PDF-".utf8))
    }
}

@Observable
public final class LibraryStore {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LibraryStore"
    )

    public static let defaultPageSize = 12

    private let repository: any StudentDataRepository
    private let progressStore: ReadingProgressStore
    private let accountID: String
    private let pageSize: Int
    private let clock: @Sendable () -> Date

    public var selectedTab: LibraryShelfTab = .discover
    public var searchQuery: String = ""
    public private(set) var catalogState: LibraryCatalogState = .idle
    public private(set) var books: [LibraryBook] = []
    public private(set) var currentPage: Int = 1
    public private(set) var totalPages: Int = 0
    public private(set) var totalCount: Int = 0
    public private(set) var isLoadingMore: Bool = false
    public private(set) var isStale: Bool = false
    public private(set) var cachedAt: Date?

    public private(set) var continueReading: [ReadingProgress] = []
    public private(set) var savedBookIDs: Set<String> = []
    public private(set) var readerTheme: ReaderTheme = .obsidianDark

    public var activeReader: ActiveLibraryReader?
    public private(set) var isOpeningReader: Bool = false
    public var readerErrorMessage: String?

    private var activeQueryTerm: String = ""

    public init(
        repository: any StudentDataRepository,
        progressStore: ReadingProgressStore = ReadingProgressStore(),
        accountID: String,
        pageSize: Int = LibraryStore.defaultPageSize,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.repository = repository
        self.progressStore = progressStore
        self.accountID = accountID
        self.pageSize = max(1, pageSize)
        self.clock = clock
    }

    public var hasNextPage: Bool {
        currentPage < totalPages
    }

    public var savedBooks: [LibraryBook] {
        continueReading.filter(\.isSaved).map(\.book)
    }

    public var filteredSavedBooks: [LibraryBook] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return savedBooks }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(query).lowercased()
        return savedBooks.filter { book in
            let haystack = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(book.title) \(book.author ?? "") \(book.isbn ?? "")"
            ).lowercased()
            return haystack.contains(needle)
        }
    }

    public func progress(for bookID: String) -> ReadingProgress? {
        continueReading.first { $0.book.id == bookID }
    }

    public func isBookSaved(_ bookID: String) -> Bool {
        savedBookIDs.contains(bookID)
    }

    public func loadInitial() async {
        await syncReadingShelf()
        if catalogState == .idle {
            await fetchCatalog(page: 1, search: searchQuery, append: false)
        }
    }

    public func refresh() async {
        await syncReadingShelf()
        await fetchCatalog(page: 1, search: searchQuery, append: false)
    }

    public func search(_ query: String) async {
        searchQuery = query
        await fetchCatalog(page: 1, search: query, append: false)
    }

    public func loadNextPage() async {
        guard hasNextPage, !isLoadingMore, catalogState != .loading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await fetchCatalog(page: currentPage + 1, search: activeQueryTerm, append: true)
    }

    public func syncReadingShelf() async {
        let items = await progressStore.continueReading(forAccountID: accountID)
        let saved = await progressStore.savedBookIDs(forAccountID: accountID)
        let theme = await progressStore.loadReaderTheme(forAccountID: accountID)
        continueReading = items
        savedBookIDs = saved
        readerTheme = theme
    }

    public func toggleSave(_ book: LibraryBook) async {
        let nextSaved = !savedBookIDs.contains(book.id)
        _ = await progressStore.setSaved(nextSaved, book: book, accountID: accountID, now: clock())
        await syncReadingShelf()
    }

    public func setReaderTheme(_ theme: ReaderTheme) async {
        readerTheme = theme
        await progressStore.saveReaderTheme(theme, forAccountID: accountID)
    }

    @discardableResult
    public func openReader(for book: LibraryBook) async -> Bool {
        guard book.hasPDF else {
            readerErrorMessage = "library.no_pdf"
            return false
        }
        guard !isOpeningReader else { return false }

        if let existing = activeReader, existing.book.id == book.id {
            return true
        }
        if activeReader != nil {
            await closeReader()
        }

        isOpeningReader = true
        readerErrorMessage = nil
        defer { isOpeningReader = false }

        do {
            let session = try await repository.startLibraryReadSession(bookID: book.id)
            async let pdfTask = repository.fetchLibraryPDFData(bookID: book.id, session: session)
            async let tocTask = fetchTOCSafely(bookID: book.id)

            let pdfData = try await pdfTask
            let tocResult = await tocTask

            let existingProgress = await progressStore.progress(forBookID: book.id, accountID: accountID)
            let inferredTotal = max(
                1,
                existingProgress?.totalPages ?? 0,
                book.pageCount ?? 0,
                tocResult.items.map(\.pageNumber).max() ?? 1
            )
            let startPage = min(max(1, existingProgress?.currentPage ?? 1), inferredTotal)
            let startedAt = clock()

            _ = await progressStore.updatePage(
                book: book,
                currentPage: startPage,
                totalPages: inferredTotal,
                accountID: accountID,
                openedAt: startedAt
            )
            await syncReadingShelf()

            activeReader = ActiveLibraryReader(
                book: book,
                session: session,
                pdfData: pdfData,
                tocSource: tocResult.source,
                tocItems: tocResult.items,
                currentPage: startPage,
                totalPages: inferredTotal,
                startedAt: startedAt
            )
            return true
        } catch {
            Self.logger.error("Failed to open library reader for \(book.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            readerErrorMessage = error.localizedDescription
            return false
        }
    }

    public func recordPageChange(_ page: Int, totalPages: Int? = nil) async {
        guard var reader = activeReader else { return }
        let resolvedTotal = max(1, totalPages ?? reader.totalPages)
        let clampedPage = min(max(1, page), resolvedTotal)
        reader.totalPages = resolvedTotal
        reader.currentPage = clampedPage
        activeReader = reader

        _ = await progressStore.updatePage(
            book: reader.book,
            currentPage: clampedPage,
            totalPages: resolvedTotal,
            accountID: accountID,
            openedAt: clock()
        )
        await syncReadingShelf()
    }

    public func closeReader(now: Date? = nil) async {
        guard let reader = activeReader else { return }
        activeReader = nil

        let endTimestamp = now ?? clock()
        let rawSeconds = Int(endTimestamp.timeIntervalSince(reader.startedAt).rounded())
        let clampedSeconds = LibraryReadSession.clampedDurationSeconds(rawSeconds)

        _ = await progressStore.updatePage(
            book: reader.book,
            currentPage: reader.currentPage,
            totalPages: reader.totalPages,
            accountID: accountID,
            openedAt: endTimestamp
        )
        await syncReadingShelf()

        do {
            _ = try await repository.endLibraryReadSession(
                bookID: reader.book.id,
                sessionID: reader.session.sessionID,
                durationSeconds: clampedSeconds
            )
        } catch {
            // Closing the reader must never trap the user when offline; log telemetry failure cleanly.
            Self.logger.warning("Library read session end telemetry failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func fetchCatalog(page: Int, search: String, append: Bool) async {
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQueryTerm = trimmed

        if !append {
            catalogState = .loading
        }

        do {
            let envelope = try await repository.fetchLibraryBooks(
                page: page,
                pageSize: pageSize,
                search: trimmed.isEmpty ? nil : trimmed
            )
            let result = envelope.value
            currentPage = result.page
            totalPages = result.totalPages
            totalCount = result.totalCount
            isStale = envelope.isStale
            cachedAt = envelope.cachedAt

            if append {
                var seen = Set(books.map(\.id))
                let newItems = result.items.filter { seen.insert($0.id).inserted }
                books.append(contentsOf: newItems)
            } else {
                books = result.items
            }
            catalogState = .loaded
        } catch {
            Self.logger.error("Failed to fetch library catalog page \(page): \(error.localizedDescription, privacy: .public)")
            if !append {
                catalogState = .failed(error.localizedDescription)
            }
        }
    }

    private func fetchTOCSafely(bookID: String) async -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        do {
            return try await repository.fetchLibraryTOC(bookID: bookID)
        } catch {
            Self.logger.warning("Library TOC unavailable for \(bookID, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return (.none, [])
        }
    }
}
