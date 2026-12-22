import CryptoKit
import Foundation
import os

/// Persistent disk-backed LRU cache for downloaded library PDFs so CoreGraphics can mmap
/// 300+ page books directly from disk without pinning tens of megabytes in Swift Data.
public actor LibraryPDFDiskCache {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LibraryPDFDiskCache"
    )
    private static let pdfMagic = Data([0x25, 0x50, 0x44, 0x46, 0x2D]) // "%PDF-"
    public static let defaultMaxCacheBytes: Int64 = 1_024 * 1024 * 1024

    public let directoryURL: URL
    public let maxCacheBytes: Int64
    private let fileManager: FileManager

    public init(
        directoryURL: URL = LibraryPDFDiskCache.defaultDirectory(),
        maxCacheBytes: Int64 = LibraryPDFDiskCache.defaultMaxCacheBytes
    ) {
        self.directoryURL = directoryURL
        self.maxCacheBytes = max(32 * 1024 * 1024, maxCacheBytes)
        self.fileManager = FileManager()
    }

    public static func defaultDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
        return caches
            .appending(path: "com.vinhkhang.vau.edu", directoryHint: .isDirectory)
            .appending(path: "pdf-cache", directoryHint: .isDirectory)
    }

    /// Returns a validated cached PDF URL and refreshes its modification date for LRU ordering.
    public func cachedFileURL(forBookID bookID: String) -> URL? {
        guard let url = try? resolvedFileURL(forBookID: bookID),
              fileManager.fileExists(atPath: url.path)
        else {
            return nil
        }
        guard Self.hasValidPDFHeader(at: url) else {
            try? fileManager.removeItem(at: url)
            return nil
        }
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return url
    }

    public func isCached(bookID: String) -> Bool {
        guard let url = try? resolvedFileURL(forBookID: bookID) else { return false }
        return fileManager.fileExists(atPath: url.path)
    }

    /// Allocates a temporary staging path on the same filesystem so final commit is an O(1) rename.
    public func makeStagingURL(forBookID bookID: String) throws -> URL {
        try ensureDirectoryExists()
        let hash = Self.bookHash(forBookID: bookID)
        return directoryURL.appending(path: "\(hash).\(UUID().uuidString).part")
    }

    /// Atomically promotes a validated staging file into the cache and enforces the LRU byte budget.
    public func commitStagedFile(from stagedURL: URL, forBookID bookID: String) throws -> URL {
        try ensureDirectoryExists()
        guard Self.hasValidPDFHeader(at: stagedURL) else {
            try? fileManager.removeItem(at: stagedURL)
            throw LocalCacheError.writeFailed("Staged file is not a valid PDF")
        }

        let targetURL = try resolvedFileURL(forBookID: bookID)
        if fileManager.fileExists(atPath: targetURL.path) {
            try? fileManager.removeItem(at: targetURL)
        }
        try fileManager.moveItem(at: stagedURL, to: targetURL)
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: targetURL.path)
        evictIfNeeded(preserving: targetURL)
        return targetURL
    }

    public func storeData(_ data: Data, forBookID bookID: String) throws -> URL {
        guard data.starts(with: Self.pdfMagic) else {
            throw LocalCacheError.writeFailed("Data is not a valid PDF")
        }
        try ensureDirectoryExists()
        let targetURL = try resolvedFileURL(forBookID: bookID)
        try data.write(to: targetURL, options: .atomic)
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: targetURL.path)
        evictIfNeeded(preserving: targetURL)
        return targetURL
    }

    public func removeStagingFile(at url: URL) {
        try? fileManager.removeItem(at: url)
    }

    public func remove(bookID: String) {
        guard let url = try? resolvedFileURL(forBookID: bookID) else { return }
        try? fileManager.removeItem(at: url)
    }

    public func clearAll() throws {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return }
        let items = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        )
        for item in items {
            try? fileManager.removeItem(at: item)
        }
    }

    public func approximateDiskSizeBytes() -> Int64 {
        Self.recursiveDirectorySizeBytes(at: directoryURL, fileManager: fileManager)
    }

    public nonisolated static func recursiveDirectorySizeBytes(
        at url: URL,
        fileManager: FileManager = .default
    ) -> Int64 {
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true
            else { continue }
            let bytes = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
            total += Int64(bytes)
        }
        return total
    }

    public nonisolated static func hasValidPDFHeader(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: pdfMagic.count) else {
            return false
        }
        return header == pdfMagic
    }

    private func evictIfNeeded(preserving protectedURL: URL) {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        struct Entry {
            let url: URL
            let size: Int64
            let modifiedAt: Date
        }

        var files: [Entry] = []
        var totalBytes: Int64 = 0
        for url in entries where url.pathExtension == "pdf" {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(values?.fileSize ?? 0)
            let modifiedAt = values?.contentModificationDate ?? .distantPast
            files.append(Entry(url: url, size: size, modifiedAt: modifiedAt))
            totalBytes += size
        }

        guard totalBytes > maxCacheBytes else { return }

        let sortedOldestFirst = files.sorted { $0.modifiedAt < $1.modifiedAt }
        for candidate in sortedOldestFirst where totalBytes > maxCacheBytes {
            if candidate.url == protectedURL { continue }
            do {
                try fileManager.removeItem(at: candidate.url)
                totalBytes -= candidate.size
            } catch {
                Self.logger.warning("Failed to evict cached PDF: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func ensureDirectoryExists() throws {
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    private func resolvedFileURL(forBookID bookID: String) throws -> URL {
        let trimmed = bookID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LocalCacheError.invalidKey
        }
        return directoryURL.appending(path: "\(Self.bookHash(forBookID: trimmed)).pdf")
    }

    private static func bookHash(forBookID bookID: String) -> String {
        let digest = SHA256.hash(data: Data(bookID.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
