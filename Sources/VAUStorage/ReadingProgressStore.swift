import Foundation
import os
import VAUCore

public actor ReadingProgressStore {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "ReadingProgressStore"
    )
    private static let unreservedComponentCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(suiteName: String? = nil) {
        self.defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    /// Matches vau.ipa LibraryReadingStore namespace (`library.reading.<Uri.encodeComponent(accountId)>`).
    public static func storageKey(forAccountID accountID: String) -> String {
        let encoded = accountID.addingPercentEncoding(withAllowedCharacters: unreservedComponentCharacters)
            ?? accountID
        return "library.reading.\(encoded)"
    }

    public static func themeStorageKey(forAccountID accountID: String) -> String {
        let encoded = accountID.addingPercentEncoding(withAllowedCharacters: unreservedComponentCharacters)
            ?? accountID
        return "library.reading.theme.\(encoded)"
    }

    public func loadAll(forAccountID accountID: String) -> [ReadingProgress] {
        let key = Self.storageKey(forAccountID: accountID)
        guard let data = defaults.data(forKey: key) else {
            return []
        }
        do {
            return try decoder.decode([ReadingProgress].self, from: data)
        } catch {
            Self.logger.warning("Failed to decode reading progress list: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    public func progress(forBookID bookID: String, accountID: String) -> ReadingProgress? {
        loadAll(forAccountID: accountID).first { $0.book.id == bookID }
    }

    public func saveProgress(_ progress: ReadingProgress, accountID: String) {
        var entries = loadAll(forAccountID: accountID)
        if let index = entries.firstIndex(where: { $0.book.id == progress.book.id }) {
            entries[index] = progress
        } else {
            entries.append(progress)
        }
        persist(entries, forAccountID: accountID)
    }

    @discardableResult
    public func updatePage(
        book: LibraryBook,
        currentPage: Int,
        totalPages: Int,
        accountID: String,
        openedAt: Date = Date()
    ) -> ReadingProgress {
        let existing = progress(forBookID: book.id, accountID: accountID)
        let updated = ReadingProgress(
            book: book,
            currentPage: currentPage,
            totalPages: max(totalPages, book.pageCount ?? 0),
            isSaved: existing?.isSaved ?? false,
            lastOpenedAt: openedAt
        )
        saveProgress(updated, accountID: accountID)
        return updated
    }

    @discardableResult
    public func setSaved(
        _ isSaved: Bool,
        book: LibraryBook,
        accountID: String,
        now: Date = Date()
    ) -> ReadingProgress {
        let existing = progress(forBookID: book.id, accountID: accountID)
        let updated = ReadingProgress(
            book: book,
            currentPage: existing?.currentPage ?? 1,
            totalPages: existing?.totalPages ?? book.pageCount ?? 0,
            isSaved: isSaved,
            lastOpenedAt: existing?.lastOpenedAt ?? now
        )
        saveProgress(updated, accountID: accountID)
        return updated
    }

    public func savedBookIDs(forAccountID accountID: String) -> Set<String> {
        Set(loadAll(forAccountID: accountID).filter(\.isSaved).map(\.book.id))
    }

    public func continueReading(forAccountID accountID: String) -> [ReadingProgress] {
        loadAll(forAccountID: accountID)
            .sorted { $0.lastOpenedAt > $1.lastOpenedAt }
    }

    public func loadReaderTheme(forAccountID accountID: String) -> ReaderTheme {
        let key = Self.themeStorageKey(forAccountID: accountID)
        guard let raw = defaults.string(forKey: key),
              let theme = ReaderTheme(rawValue: raw)
        else {
            return .obsidianDark
        }
        return theme
    }

    public func saveReaderTheme(_ theme: ReaderTheme, forAccountID accountID: String) {
        let key = Self.themeStorageKey(forAccountID: accountID)
        defaults.set(theme.rawValue, forKey: key)
    }

    public func clear(forAccountID accountID: String) {
        defaults.removeObject(forKey: Self.storageKey(forAccountID: accountID))
        defaults.removeObject(forKey: Self.themeStorageKey(forAccountID: accountID))
    }

    private func persist(_ entries: [ReadingProgress], forAccountID accountID: String) {
        let key = Self.storageKey(forAccountID: accountID)
        do {
            let data = try encoder.encode(entries)
            defaults.set(data, forKey: key)
        } catch {
            Self.logger.error("Failed to encode reading progress list: \(error.localizedDescription, privacy: .public)")
        }
    }
}
