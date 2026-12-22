import Foundation
import Testing
import VAUStorage

@Suite("KeychainStore")
struct KeychainStoreTests {
    private struct SamplePayload: Codable, Equatable, Sendable {
        let code: String
        let createdAt: Date
    }

    @Test func readsWritesUpdatesAndDeletesAcrossIsolatedServices() throws {
        let backend = MemoryKeychainBackend()
        let serviceA = KeychainStore(backend: backend, service: "vau.service.a")
        let serviceB = KeychainStore(
            backend: backend,
            service: "vau.service.b",
            protection: .biometryCurrentSetAfterFirstUnlock
        )

        try serviceA.writeString("token-a", forKey: "token")
        try serviceB.writeString("token-b", forKey: "token")

        #expect(try serviceA.readString(forKey: "token") == "token-a")
        #expect(try serviceB.readString(forKey: "token") == "token-b")
        #expect(backend.storedProtection(service: "vau.service.b", account: "token") == .biometryCurrentSetAfterFirstUnlock)

        try serviceA.clearService()
        #expect(try serviceA.readString(forKey: "token") == nil)
        #expect(try serviceB.readString(forKey: "token") == "token-b")
    }

    @Test func roundTripsCodableValuesAndRejectsCorruptUTF8() throws {
        let backend = MemoryKeychainBackend()
        let store = KeychainStore(backend: backend, service: "vau.service.codable")
        let date = Date(timeIntervalSince1970: 1_760_000_000)
        let sample = SamplePayload(code: "2254810128", createdAt: date)

        try store.writeCodable(sample, forKey: "payload")
        let restored = try store.readCodable(SamplePayload.self, forKey: "payload")
        #expect(restored == sample)

        try store.writeData(Data([0xff, 0xfe, 0xfd]), forKey: "bad-utf8")
        #expect(throws: KeychainError.invalidUTF8Data) {
            _ = try store.readString(forKey: "bad-utf8")
        }
    }
}
