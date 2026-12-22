import CryptoKit
import Foundation
import Testing
import VAUCrypto

@Suite("AdmissionEncryptor")
struct AdmissionEncryptorTests {
    private let syntheticKeyBytes = Data((0..<32).map { UInt8(($0 * 7 + 19) & 0xff) })
    private let fixedNonce = Data([0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xa0, 0xb0, 0xc0])

    @Test func matchesExactRecoveredAES256GCMWireFormat() throws {
        let base64Key = syntheticKeyBytes.base64EncodedString()
        let token = try AdmissionEncryptor.encrypt(
            studentCode: "  2254810128  ",
            base64Key: base64Key,
            nonce: fixedNonce
        )

        #expect(!token.contains("="))
        #expect(!token.contains("+"))
        #expect(!token.contains("/"))

        let wireBytes = try #require(Base64URL.decode(token))
        let expectedPlaintext = Data("2254810128".utf8)
        #expect(wireBytes.count == 12 + expectedPlaintext.count + 16)
        #expect(Data(wireBytes.prefix(12)) == fixedNonce)

        // Independent CryptoKit verification confirming empty AAD and nonce||ciphertext||mac order.
        let key = SymmetricKey(data: syntheticKeyBytes)
        let manualBox = try AES.GCM.SealedBox(
            nonce: try AES.GCM.Nonce(data: wireBytes.prefix(12)),
            ciphertext: wireBytes.dropFirst(12).dropLast(16),
            tag: wireBytes.suffix(16)
        )
        let opened = try AES.GCM.open(manualBox, using: key, authenticating: Data())
        #expect(opened == expectedPlaintext)

        let decrypted = try AdmissionEncryptor.decrypt(token: token, base64Key: base64Key)
        #expect(decrypted == "2254810128")
    }

    @Test func supportsBase64URLKeyFallbackAndRandomNonce() throws {
        let base64URLKey = Base64URL.encode(syntheticKeyBytes, padded: false)
        let first = try AdmissionEncryptor.encrypt(studentCode: "2254810128", base64Key: base64URLKey)
        let second = try AdmissionEncryptor.encrypt(studentCode: "2254810128", base64Key: base64URLKey)

        #expect(first != second)
        #expect(try AdmissionEncryptor.decrypt(token: first, base64Key: base64URLKey) == "2254810128")
        #expect(try AdmissionEncryptor.decrypt(token: second, base64Key: base64URLKey) == "2254810128")
    }

    @Test func rejectsBlankStudentCodeInvalidKeyLengthAndTamperedTag() throws {
        let validKey = syntheticKeyBytes.base64EncodedString()
        #expect(throws: AdmissionEncryptionError.emptyStudentCode) {
            try AdmissionEncryptor.encrypt(studentCode: "   ", base64Key: validKey)
        }

        let shortKey = Data(repeating: 0xab, count: 16).base64EncodedString()
        #expect(throws: AdmissionEncryptionError.invalidKeyLength(actual: 16, expected: 32)) {
            try AdmissionEncryptor.encrypt(studentCode: "2254810128", base64Key: shortKey)
        }

        #expect(throws: AdmissionEncryptionError.invalidNonceLength(actual: 8, expected: 12)) {
            try AdmissionEncryptor.encrypt(
                studentCode: "2254810128",
                base64Key: validKey,
                nonce: Data(repeating: 1, count: 8)
            )
        }

        let token = try AdmissionEncryptor.encrypt(
            studentCode: "2254810128",
            base64Key: validKey,
            nonce: fixedNonce
        )
        var raw = try #require(Base64URL.decode(token))
        raw[raw.count - 1] ^= 0xff
        let tampered = Base64URL.encode(raw, padded: false)

        #expect(throws: AdmissionEncryptionError.decryptionFailed) {
            try AdmissionEncryptor.decrypt(token: tampered, base64Key: validKey)
        }
    }
}
