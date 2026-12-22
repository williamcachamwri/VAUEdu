import Foundation

public enum ReaderTheme: String, Codable, Hashable, Sendable, CaseIterable {
    case light
    case paper
    case obsidianDark
}

public struct LibraryBook: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let author: String?
    public let publisher: String?
    public let publicationYear: Int?
    public let isbn: String?
    public let location: String?
    public let description: String?
    public let coverURL: URL?
    public let pageCount: Int?
    public let hasPDF: Bool

    public init(
        id: String,
        title: String,
        author: String? = nil,
        publisher: String? = nil,
        publicationYear: Int? = nil,
        isbn: String? = nil,
        location: String? = nil,
        description: String? = nil,
        coverURL: URL? = nil,
        pageCount: Int? = nil,
        hasPDF: Bool = true
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.publisher = publisher
        self.publicationYear = publicationYear
        self.isbn = isbn
        self.location = location
        self.description = description
        self.coverURL = coverURL
        self.pageCount = pageCount
        self.hasPDF = hasPDF
    }
}

public struct LibraryPage: Codable, Hashable, Sendable {
    public let items: [LibraryBook]
    public let page: Int
    public let pageSize: Int
    public let totalCount: Int
    public let totalPages: Int

    public init(
        items: [LibraryBook],
        page: Int,
        pageSize: Int,
        totalCount: Int,
        totalPages: Int
    ) {
        self.items = items
        self.page = max(1, page)
        self.pageSize = max(1, pageSize)
        self.totalCount = max(0, totalCount)
        self.totalPages = max(0, totalPages)
    }

    public var hasNextPage: Bool {
        page < totalPages
    }
}

public enum LibraryTOCSource: String, Codable, Hashable, Sendable {
    case manual
    case pdfOutline = "pdf-outline"
    case none
}

public struct LibraryTOCItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let pageNumber: Int
    public let level: Int
    public let children: [LibraryTOCItem]

    public init(
        id: String,
        title: String,
        pageNumber: Int,
        level: Int = 0,
        children: [LibraryTOCItem] = []
    ) {
        self.id = id
        self.title = title
        self.pageNumber = max(1, pageNumber)
        self.level = max(0, level)
        self.children = children
    }
}

public struct LibraryReadSession: Codable, Hashable, Sendable {
    public static let maxDurationSeconds = 86_400

    public let bookID: String
    public let sessionID: String
    public let viewMode: String
    public let filePath: String
    public let startedAt: Date

    public init(
        bookID: String,
        sessionID: String,
        viewMode: String = "native",
        filePath: String,
        startedAt: Date = Date()
    ) {
        self.bookID = bookID
        self.sessionID = sessionID
        self.viewMode = viewMode
        self.filePath = filePath
        self.startedAt = startedAt
    }

    /// Matches LibraryReaderApi.start contract verifying relative /api/mobile file URL.
    public var isValidNativeSession: Bool {
        viewMode == "native"
            && !sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && filePath == Self.expectedFilePath(forBookID: bookID)
    }

    /// Production library.vau.edu.vn authenticated web reader fallback (/api/books/{id}/file).
    public var isWebSession: Bool {
        viewMode == "web"
            && !sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && filePath == Self.expectedWebFilePath(forBookID: bookID)
    }

    public var isValidSession: Bool {
        isValidNativeSession || isWebSession
    }

    public static func expectedFilePath(forBookID bookID: String) -> String {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
        )
        let encoded = bookID.addingPercentEncoding(withAllowedCharacters: allowed) ?? bookID
        return "/api/mobile/books/\(encoded)/file"
    }

    public static func expectedWebFilePath(forBookID bookID: String) -> String {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
        )
        let encoded = bookID.addingPercentEncoding(withAllowedCharacters: allowed) ?? bookID
        return "/api/books/\(encoded)/file"
    }

    public static func clampedDurationSeconds(_ rawSeconds: Int) -> Int {
        min(max(0, rawSeconds), maxDurationSeconds)
    }
}

public struct ReadingProgress: Codable, Hashable, Sendable, Identifiable {
    public var id: String { book.id }

    public let book: LibraryBook
    public let currentPage: Int
    public let totalPages: Int
    public let isSaved: Bool
    public let lastOpenedAt: Date

    public init(
        book: LibraryBook,
        currentPage: Int,
        totalPages: Int,
        isSaved: Bool = false,
        lastOpenedAt: Date = Date()
    ) {
        self.book = book
        self.totalPages = max(0, totalPages)
        if self.totalPages > 0 {
            self.currentPage = min(max(1, currentPage), self.totalPages)
        } else {
            self.currentPage = max(1, currentPage)
        }
        self.isSaved = isSaved
        self.lastOpenedAt = lastOpenedAt
    }

    public var progressFraction: Double {
        guard totalPages > 0 else { return 0 }
        return min(max(Double(currentPage) / Double(totalPages), 0), 1)
    }
}

public struct LibraryDownloadProgress: Equatable, Hashable, Sendable {
    public let bytesReceived: Int64
    public let expectedBytes: Int64?

    public init(bytesReceived: Int64, expectedBytes: Int64? = nil) {
        self.bytesReceived = max(0, bytesReceived)
        if let expectedBytes, expectedBytes > 0 {
            self.expectedBytes = expectedBytes
        } else {
            self.expectedBytes = nil
        }
    }

    public var fraction: Double? {
        guard let expectedBytes, expectedBytes > 0 else { return nil }
        return min(max(Double(bytesReceived) / Double(expectedBytes), 0), 1)
    }
}
