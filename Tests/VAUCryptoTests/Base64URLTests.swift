import Foundation
import Testing
import VAUCrypto

@Suite("Base64URL")
struct Base64URLTests {
    @Test func encodesUnpaddedURLSafeAlphabet() {
        let raw = Data([0xfb, 0xff, 0xbf, 0x3e, 0x3f])
        let encoded = Base64URL.encode(raw, padded: false)
        #expect(!encoded.contains("+"))
        #expect(!encoded.contains("/"))
        #expect(!encoded.contains("="))
        #expect(Base64URL.decode(encoded) == raw)
    }

    @Test func decodesStandardAndBase64URLKeys() {
        let keyBytes = Data((0..<32).map { UInt8(($0 * 11 + 3) & 0xff) })
        let standard = keyBytes.base64EncodedString()
        let urlSafe = Base64URL.encode(keyBytes, padded: false)

        #expect(Base64URL.decodeStandardOrURL(standard) == keyBytes)
        #expect(Base64URL.decodeStandardOrURL(urlSafe) == keyBytes)
    }

    @Test func rejectsEmptyAndMalformedLengthInputs() {
        #expect(Base64URL.decode("") == nil)
        #expect(Base64URL.decode("   ") == nil)
        #expect(Base64URL.decode("a") == nil)
        #expect(Base64URL.decode("@@@") == nil)
    }
}
