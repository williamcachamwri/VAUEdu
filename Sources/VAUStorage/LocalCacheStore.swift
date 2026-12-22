import CryptoKit
import Foundation
import os
import VAUCore

public enum LocalCacheError: Error, Equatable, Sendable {
    case invalidKey
    case writeFailed(String)
}

public actor LocalCacheStore {
    private struct StoredRecord<Value: Codable & Sendable>: Codable, Sendable {
        let value: Value
        let cachedAt: Date
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LocalCacheStore"
    )

    public let directoryURL: URL
    private let fileManager: FileManager

    public init(directoryURL: URL = LocalCacheStore.defaultCacheDirectory()) {
        self.directoryURL = directoryURL
        self.fileManager = FileManager()
    }

    public static func defaultCacheDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
        return caches
            .appending(path: "com.vinhkhang.vau.edu", directoryHint: .isDirectory)
            .appending(path: "offline-cache", directoryHint: .isDirectory)
    }

    public func save<Value: Codable & Sendable>(
        _ value: Value,
        forKey key: String,
        at timestamp: Date = Date()
    ) throws {
        let fileURL = try resolvedFileURL(forKey: key)
        try ensureDirectoryExists()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload: Data
        do {
            payload = try encoder.encode(StoredRecord(value: value, cachedAt: timestamp))
            try payload.write(to: fileURL, options: .atomic)
        } catch {
            Self.logger.error("Failed to persist cache key: \(error.localizedDescription, privacy: .public)")
            throw LocalCacheError.writeFailed(error.localizedDescription)
        }
    }

    public func load<Value: Codable & Sendable>(
        _ type: Value.Type,
        forKey key: String,
        maxAge: TimeInterval? = nil,
        now: Date = Date(),
        staleNote: String? = nil
    ) -> CacheEnvelope<Value>? {
        guard let fileURL = try? resolvedFileURL(forKey: key),
              fileManager.fileExists(atPath: fileURL.path)
        else {
            return nil
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let data = try Data(contentsOf: fileURL)
            let record = try decoder.decode(StoredRecord<Value>.self, from: data)
            let isStale = maxAge.map { now.timeIntervalSince(record.cachedAt) > $0 } ?? false
            return CacheEnvelope(
                value: record.value,
                cachedAt: record.cachedAt,
                isStale: isStale,
                sourceNote: isStale ? staleNote : nil
            )
        } catch {
            Self.logger.warning("Discarding unreadable cache entry: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    public func remove(forKey key: String) throws {
        let fileURL = try resolvedFileURL(forKey: key)
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        try fileManager.removeItem(at: fileURL)
    }

    public func clearAll() throws {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return }
        let items = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        )
        for item in items {
            try fileManager.removeItem(at: item)
        }
    }

    public func approximateDiskSizeBytes() -> Int64 {
        guard fileManager.fileExists(atPath: directoryURL.path),
              let items = try? fileManager.contentsOfDirectory(
                  at: directoryURL,
                  includingPropertiesForKeys: [.fileSizeKey]
              )
        else {
            return 0
        }

        return items.reduce(into: Int64(0)) { total, item in
            let values = try? item.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
    }

    private func ensureDirectoryExists() throws {
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    private func resolvedFileURL(forKey key: String) throws -> URL {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LocalCacheError.invalidKey
        }
        // Hash keys with SHA-256 so arbitrary query-bearing keys never escape the cache directory.
        let digest = SHA256.hash(data: Data(trimmed.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return directoryURL.appending(path: "\(hex).json")
    }
}
