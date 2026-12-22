import Foundation
import Testing
import VAUCore
import VAUStorage

@Suite("LocalCacheStore")
struct LocalCacheStoreTests {
    private struct CachedItem: Codable, Equatable, Sendable {
        let id: String
        let gpa: Double
    }

    @Test func savesLoadsDetectsStalenessAndClearsAtomically() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "vau-cache-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalCacheStore(directoryURL: tempDir)
        let savedAt = Date(timeIntervalSince1970: 1_760_000_000)
        let item = CachedItem(id: "2254810128", gpa: 3.46)

        try await store.save(item, forKey: "grades/student:2254810128", at: savedAt)

        let fresh = await store.load(
            CachedItem.self,
            forKey: "grades/student:2254810128",
            maxAge: 300,
            now: savedAt.addingTimeInterval(120)
        )
        #expect(fresh?.value == item)
        #expect(fresh?.isStale == false)

        let stale = await store.load(
            CachedItem.self,
            forKey: "grades/student:2254810128",
            maxAge: 300,
            now: savedAt.addingTimeInterval(600),
            staleNote: "offline"
        )
        #expect(stale?.value == item)
        #expect(stale?.isStale == true)
        #expect(stale?.sourceNote == "offline")
        #expect(await store.approximateDiskSizeBytes() > 0)

        try await store.clearAll()
        #expect(await store.load(CachedItem.self, forKey: "grades/student:2254810128") == nil)
        #expect(await store.approximateDiskSizeBytes() == 0)
    }

    @Test func rejectsBlankCacheKey() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "vau-cache-blank-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalCacheStore(directoryURL: tempDir)
        await #expect(throws: LocalCacheError.invalidKey) {
            try await store.save(CachedItem(id: "x", gpa: 1.0), forKey: "   ")
        }
    }
}
