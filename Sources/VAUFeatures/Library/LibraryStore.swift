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

nonisolated public struct LibraryPDFSearchMatch: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let pageNumber: Int
    public let snippet: String

    public init(id: String, pageNumber: Int, snippet: String) {
        self.id = id
        self.pageNumber = max(1, pageNumber)
        self.snippet = snippet
    }
}

/// Bridges async off-main-thread full-text search between LibraryReaderChromeView and PDFKit.
@Observable
public final class LibraryPDFSearchController {
    public var query: String = ""
    public private(set) var matches: [LibraryPDFSearchMatch] = []
    public private(set) var isSearching: Bool = false

    private var searchHandler: (@MainActor (String) async -> [LibraryPDFSearchMatch])?
    private var jumpToMatchHandler: (@MainActor (LibraryPDFSearchMatch) -> Void)?
    private var clearHighlightHandler: (@MainActor () -> Void)?
    private var activeSearchTask: Task<Void, Never>?

    public init() {}

    public func register(
        search: @escaping @MainActor (String) async -> [LibraryPDFSearchMatch],
        jumpToMatch: @escaping @MainActor (LibraryPDFSearchMatch) -> Void,
        clearHighlight: @escaping @MainActor () -> Void
    ) {
        self.searchHandler = search
        self.jumpToMatchHandler = jumpToMatch
        self.clearHighlightHandler = clearHighlight
    }

    public func unregister() {
        activeSearchTask?.cancel()
        activeSearchTask = nil
        searchHandler = nil
        jumpToMatchHandler = nil
        clearHighlightHandler = nil
    }

    public var isAvailable: Bool {
        searchHandler != nil
    }

    public func performSearch(_ rawQuery: String) {
        query = rawQuery
        activeSearchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, let searchHandler else {
            matches = []
            isSearching = false
            clearHighlightHandler?()
            return
        }

        isSearching = true
        activeSearchTask = Task { [weak self] in
            let found = await searchHandler(trimmed)
            guard !Task.isCancelled, let self else { return }
            self.matches = found
            self.isSearching = false
        }
    }

    public func selectMatch(_ match: LibraryPDFSearchMatch) {
        jumpToMatchHandler?(match)
    }

    public func clear() {
        activeSearchTask?.cancel()
        activeSearchTask = nil
        query = ""
        matches = []
        isSearching = false
        clearHighlightHandler?()
    }
}

public struct LibraryPDFReaderContext {
    public let bookID: String
    public let fileURL: URL?
    public let data: Data
    public let searchController: LibraryPDFSearchController
    public let onDocumentMetadata: @MainActor (Int, [LibraryTOCItem]) -> Void

    public init(
        bookID: String,
        fileURL: URL? = nil,
        data: Data = Data(),
        searchController: LibraryPDFSearchController = LibraryPDFSearchController(),
        onDocumentMetadata: @escaping @MainActor (Int, [LibraryTOCItem]) -> Void = { _, _ in }
    ) {
        self.bookID = bookID
        self.fileURL = fileURL
        self.data = data
        self.searchController = searchController
        self.onDocumentMetadata = onDocumentMetadata
    }
}

nonisolated public struct ActiveLibraryReader: Equatable, Sendable, Identifiable {
    public var id: String { session.sessionID }

    public let book: LibraryBook
    public var session: LibraryReadSession
    public let pdfFileURL: URL?
    public let pdfData: Data
    public var tocSource: LibraryTOCSource
    public var tocItems: [LibraryTOCItem]
    public var currentPage: Int
    public var totalPages: Int
    public let startedAt: Date

    public init(
        book: LibraryBook,
        session: LibraryReadSession,
        pdfFileURL: URL? = nil,
        pdfData: Data = Data(),
        tocSource: LibraryTOCSource,
        tocItems: [LibraryTOCItem],
        currentPage: Int,
        totalPages: Int,
        startedAt: Date
    ) {
        self.book = book
        self.session = session
        self.pdfFileURL = pdfFileURL
        self.pdfData = pdfData
        self.tocSource = tocSource
        self.tocItems = tocItems
        let safeTotal = max(1, totalPages)
        self.totalPages = safeTotal
        self.currentPage = min(max(1, currentPage), safeTotal)
        self.startedAt = startedAt
    }

    public static func == (lhs: ActiveLibraryReader, rhs: ActiveLibraryReader) -> Bool {
        // Avoid O(N) byte comparisons on 50+ MB PDF Data payloads during SwiftUI state diffs.
        lhs.book.id == rhs.book.id
            && lhs.session == rhs.session
            && lhs.pdfFileURL == rhs.pdfFileURL
            && lhs.pdfData.count == rhs.pdfData.count
            && lhs.tocSource == rhs.tocSource
            && lhs.tocItems == rhs.tocItems
            && lhs.currentPage == rhs.currentPage
            && lhs.totalPages == rhs.totalPages
            && lhs.startedAt == rhs.startedAt
    }

    public var hasValidPDFHeader: Bool {
        let magic = Data("%PDF-".utf8)
        if !pdfData.isEmpty {
            return pdfData.starts(with: magic)
        }
        if let pdfFileURL {
            return LibraryPDFDiskCache.hasValidPDFHeader(at: pdfFileURL)
        }
        return false
    }
}

@Observable
public final class LibraryStore {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LibraryStore"
    )

    public static let defaultPageSize = 24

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
    public private(set) var isSearching: Bool = false
    public private(set) var isStale: Bool = false
    public private(set) var cachedAt: Date?

    public private(set) var continueReading: [ReadingProgress] = []
    public private(set) var savedBookIDs: Set<String> = []
    public private(set) var readerTheme: ReaderTheme = .obsidianDark

    public var activeReader: ActiveLibraryReader?
    public private(set) var isOpeningReader: Bool = false
    public private(set) var openingBookID: String?
    public private(set) var downloadProgress: LibraryDownloadProgress?
    public private(set) var cachedBookIDs: Set<String> = []
    public var readerErrorMessage: String?

    private var activeQueryTerm: String = ""
    private var progressByBookID: [String: ReadingProgress] = [:]
    private var queryCache: [String: LibraryPage] = [:]
    private var loadedDiscoverPool: [String: LibraryBook] = [:]
    private var catalogGeneration: UInt64 = 0
    private var hasWarmedSession: Bool = false

    private var openingTask: Task<Bool, Never>?
    private var backgroundSessionTask: Task<Void, Never>?
    private var pagePersistDebounceTask: Task<Void, Never>?
    private var liveReaderPage: Int = 1
    private var liveReaderTotalPages: Int = 1
    private var activeServerSessionID: String?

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
        progressByBookID[bookID]
    }

    public func isBookSaved(_ bookID: String) -> Bool {
        savedBookIDs.contains(bookID)
    }

    public func isBookCachedOffline(_ bookID: String) -> Bool {
        cachedBookIDs.contains(bookID)
    }

    public func checkCachedStatus(for bookID: String) async {
        if await repository.cachedLibraryPDFURL(bookID: bookID) != nil {
            cachedBookIDs.insert(bookID)
        } else {
            cachedBookIDs.remove(bookID)
        }
    }

    public func warmLibrarySession() {
        guard !hasWarmedSession else { return }
        hasWarmedSession = true
        Task.detached(priority: .utility) { [repository] in
            await repository.warmLibrarySession()
        }
    }

    public func loadInitial() async {
        await syncReadingShelf()
        if catalogState == .idle {
            await fetchCatalog(page: 1, search: searchQuery, append: false, bypassMemoryCache: false)
        }
    }

    public func refresh() async {
        queryCache.removeAll()
        await syncReadingShelf()
        await fetchCatalog(page: 1, search: searchQuery, append: false, bypassMemoryCache: true)
    }

    public func search(_ query: String) async {
        searchQuery = query
        await fetchCatalog(page: 1, search: query, append: false, bypassMemoryCache: false)
    }

    /// Provides instant local filtering over already-loaded books while the debounced server query runs.
    public func applyInstantLocalFilter(for rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = trimmed.lowercased()
        if let cached = queryCache[cacheKey] {
            books = cached.items
            currentPage = cached.page
            totalPages = cached.totalPages
            totalCount = cached.totalCount
            catalogState = .loaded
            return
        }
        guard !trimmed.isEmpty, !loadedDiscoverPool.isEmpty else { return }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        let matches = loadedDiscoverPool.values
            .filter { book in
                let haystack = RoomCodeNormalizer.foldVietnameseDiacritics(
                    "\(book.title) \(book.author ?? "") \(book.isbn ?? "")"
                ).lowercased()
                return haystack.contains(needle)
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if !matches.isEmpty {
            books = matches
            catalogState = .loaded
        }
    }

    public func loadNextPage() async {
        guard hasNextPage, !isLoadingMore, catalogState != .loading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await fetchCatalog(page: currentPage + 1, search: activeQueryTerm, append: true, bypassMemoryCache: true)
    }

    public func syncReadingShelf() async {
        let items = await progressStore.continueReading(forAccountID: accountID)
        let saved = await progressStore.savedBookIDs(forAccountID: accountID)
        let theme = await progressStore.loadReaderTheme(forAccountID: accountID)
        continueReading = items
        progressByBookID = Dictionary(items.map { ($0.book.id, $0) }, uniquingKeysWith: { first, _ in first })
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

    public func cancelOpeningReader() {
        openingTask?.cancel()
        openingTask = nil
        isOpeningReader = false
        openingBookID = nil
        downloadProgress = nil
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
        openingBookID = book.id
        downloadProgress = nil
        readerErrorMessage = nil

        let task = Task<Bool, Never> { @MainActor in
            await self.performOpenReader(for: book)
        }
        openingTask = task
        let result = await task.value
        openingTask = nil
        isOpeningReader = false
        openingBookID = nil
        downloadProgress = nil
        return result
    }

    private func performOpenReader(for book: LibraryBook) async -> Bool {
        do {
            // Instant fast-path: if the PDF is already cached on disk, open immediately (<50ms)
            // and fetch server read-session + TOC asynchronously without blocking the user.
            if let cachedURL = await repository.cachedLibraryPDFURL(bookID: book.id) {
                cachedBookIDs.insert(book.id)
                let existingProgress = await progressStore.progress(forBookID: book.id, accountID: accountID)
                let inferredTotal = max(1, existingProgress?.totalPages ?? 0, book.pageCount ?? 0)
                let startPage = min(max(1, existingProgress?.currentPage ?? 1), inferredTotal)
                let startedAt = clock()
                let placeholderSession = LibraryReadSession(
                    bookID: book.id,
                    sessionID: "cached-\(book.id)-\(Int(startedAt.timeIntervalSince1970))",
                    viewMode: "web",
                    filePath: LibraryReadSession.expectedWebFilePath(forBookID: book.id),
                    startedAt: startedAt
                )

                liveReaderPage = startPage
                liveReaderTotalPages = inferredTotal
                activeServerSessionID = nil

                activeReader = ActiveLibraryReader(
                    book: book,
                    session: placeholderSession,
                    pdfFileURL: cachedURL,
                    pdfData: Data(),
                    tocSource: .none,
                    tocItems: [],
                    currentPage: startPage,
                    totalPages: inferredTotal,
                    startedAt: startedAt
                )

                startBackgroundSessionAndTOC(for: book)
                return true
            }

            // First-time download path: stream directly to disk with live progress and zero 50 MB RAM buffer.
            let session = try await repository.startLibraryReadSession(bookID: book.id)
            try Task.checkCancellation()

            async let tocTask = fetchTOCSafely(bookID: book.id)
            let pdfFileURL = try await repository.fetchLibraryPDFFile(
                bookID: book.id,
                session: session
            ) { [weak self] progress in
                Task { @MainActor [weak self] in
                    self?.downloadProgress = progress
                }
            }
            try Task.checkCancellation()

            let tocResult = await tocTask
            cachedBookIDs.insert(book.id)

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

            liveReaderPage = startPage
            liveReaderTotalPages = inferredTotal
            activeServerSessionID = session.sessionID

            activeReader = ActiveLibraryReader(
                book: book,
                session: session,
                pdfFileURL: pdfFileURL,
                pdfData: Data(),
                tocSource: tocResult.source,
                tocItems: tocResult.items,
                currentPage: startPage,
                totalPages: inferredTotal,
                startedAt: startedAt
            )
            return true
        } catch is CancellationError {
            return false
        } catch {
            Self.logger.error("Failed to open library reader for \(book.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            readerErrorMessage = error.localizedDescription
            return false
        }
    }

    private func startBackgroundSessionAndTOC(for book: LibraryBook) {
        backgroundSessionTask?.cancel()
        backgroundSessionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            async let sessionAttempt: LibraryReadSession? = {
                try? await self.repository.startLibraryReadSession(bookID: book.id)
            }()
            async let tocAttempt = self.fetchTOCSafely(bookID: book.id)

            let (remoteSession, tocResult) = await (sessionAttempt, tocAttempt)
            guard !Task.isCancelled, var current = self.activeReader, current.book.id == book.id else {
                return
            }

            if let remoteSession {
                self.activeServerSessionID = remoteSession.sessionID
            }
            if !tocResult.items.isEmpty && current.tocItems.isEmpty {
                current.tocSource = tocResult.source
                current.tocItems = tocResult.items
                self.activeReader = current
            }
        }
    }

    /// High-frequency scroll hook: avoids mutating @Observable activeReader or triggering parent view
    /// re-renders on every page turn while debouncing disk persistence cleanly.
    public func recordScrollPage(_ page: Int, totalPages: Int) {
        guard let reader = activeReader else { return }
        let resolvedTotal = max(1, totalPages, liveReaderTotalPages)
        let clampedPage = min(max(1, page), resolvedTotal)
        liveReaderPage = clampedPage
        liveReaderTotalPages = resolvedTotal

        pagePersistDebounceTask?.cancel()
        let book = reader.book
        pagePersistDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            _ = await self.progressStore.updatePage(
                book: book,
                currentPage: self.liveReaderPage,
                totalPages: self.liveReaderTotalPages,
                accountID: self.accountID,
                openedAt: self.clock()
            )
        }
    }

    /// Receives authoritative page count and embedded PDF outline from PDFKit after background document load.
    public func applyDocumentMetadata(
        bookID: String,
        pageCount: Int,
        outlineTOC: [LibraryTOCItem]
    ) {
        guard var reader = activeReader, reader.book.id == bookID else { return }
        let resolvedTotal = max(1, pageCount)
        liveReaderTotalPages = resolvedTotal

        var changed = false
        if reader.totalPages != resolvedTotal {
            reader.totalPages = resolvedTotal
            reader.currentPage = min(max(1, liveReaderPage), resolvedTotal)
            changed = true
        }
        if reader.tocItems.isEmpty && !outlineTOC.isEmpty {
            reader.tocSource = .pdfOutline
            reader.tocItems = outlineTOC
            changed = true
        }
        if changed {
            activeReader = reader
        }
    }

    public func recordPageChange(_ page: Int, totalPages: Int? = nil) async {
        guard var reader = activeReader else { return }
        let resolvedTotal = max(1, totalPages ?? reader.totalPages)
        let clampedPage = min(max(1, page), resolvedTotal)
        liveReaderPage = clampedPage
        liveReaderTotalPages = resolvedTotal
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

        pagePersistDebounceTask?.cancel()
        pagePersistDebounceTask = nil
        backgroundSessionTask?.cancel()
        backgroundSessionTask = nil

        let finalTotal = max(1, liveReaderTotalPages, reader.totalPages)
        let finalPage = min(max(1, liveReaderPage), finalTotal)
        let serverSessionID = activeServerSessionID ?? (reader.session.sessionID.hasPrefix("cached-") ? nil : reader.session.sessionID)
        activeServerSessionID = nil

        let endTimestamp = now ?? clock()
        let rawSeconds = Int(endTimestamp.timeIntervalSince(reader.startedAt).rounded())
        let clampedSeconds = LibraryReadSession.clampedDurationSeconds(rawSeconds)

        _ = await progressStore.updatePage(
            book: reader.book,
            currentPage: finalPage,
            totalPages: finalTotal,
            accountID: accountID,
            openedAt: endTimestamp
        )
        await syncReadingShelf()

        guard let serverSessionID else { return }
        do {
            _ = try await repository.endLibraryReadSession(
                bookID: reader.book.id,
                sessionID: serverSessionID,
                durationSeconds: clampedSeconds
            )
        } catch {
            // Closing the reader must never trap the user when offline; log telemetry failure cleanly.
            Self.logger.warning("Library read session end telemetry failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func fetchCatalog(
        page: Int,
        search: String,
        append: Bool,
        bypassMemoryCache: Bool
    ) async {
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = trimmed.lowercased()
        activeQueryTerm = trimmed

        if !append && page == 1 && !bypassMemoryCache, let cached = queryCache[cacheKey] {
            books = cached.items
            currentPage = cached.page
            totalPages = cached.totalPages
            totalCount = cached.totalCount
            catalogState = .loaded
            isSearching = false
            return
        }

        catalogGeneration &+= 1
        let requestGeneration = catalogGeneration

        if !append {
            if books.isEmpty {
                catalogState = .loading
            } else {
                isSearching = true
            }
        }

        do {
            let envelope = try await repository.fetchLibraryBooks(
                page: page,
                pageSize: pageSize,
                search: trimmed.isEmpty ? nil : trimmed
            )
            guard requestGeneration == catalogGeneration else { return }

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
                if trimmed.isEmpty {
                    queryCache[""] = LibraryPage(
                        items: books,
                        page: currentPage,
                        pageSize: result.pageSize,
                        totalCount: totalCount,
                        totalPages: totalPages
                    )
                }
            } else {
                books = result.items
                queryCache[cacheKey] = result
            }

            for item in result.items {
                loadedDiscoverPool[item.id] = item
            }

            catalogState = .loaded
            isSearching = false
        } catch {
            guard requestGeneration == catalogGeneration else { return }
            Self.logger.error("Failed to fetch library catalog page \(page): \(error.localizedDescription, privacy: .public)")
            isSearching = false
            if !append && books.isEmpty {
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
