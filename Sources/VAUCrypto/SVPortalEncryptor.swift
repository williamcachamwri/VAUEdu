import CommonCrypto
import Foundation

/// Password encryption used by `sv.vau.edu.vn` (`PMTEncryptData` in the login page JS).
///
/// `key = PBKDF2-HMAC-SHA1(password = UTF8(privateKeyHex), salt = "CryptographyPMT-EMS",
///                         iterations = 1000, keyLength = 16)`
/// `ciphertext = AES-128-CBC-PKCS7(password, key, iv = hex("e84ad660c4721ae0e84ad660c4721ae0"))`
public enum SVPortalEncryptor: Sendable {
    public enum Error: Swift.Error, LocalizedError, Equatable, Sendable {
        case invalidPrivateKeyHex
        case keyDerivationFailed(Int32)
        case encryptionFailed(Int32)

        public var errorDescription: String? {
            switch self {
            case .invalidPrivateKeyHex: "Mã khóa đăng nhập không hợp lệ."
            case let .keyDerivationFailed(status): "Không thể tạo khóa đăng nhập (CCStatus \(status))."
            case let .encryptionFailed(status): "Không thể mã hóa mật khẩu (CCStatus \(status))."
            }
        }
    }

    private static let salt = Array("CryptographyPMT-EMS".utf8)
    private static let iv = hexBytes("e84ad660c4721ae0e84ad660c4721ae0")!
    private static let keyLength = 16
    private static let iterations: UInt32 = 1000

    public static func encryptPassword(_ password: String, privateKeyHex: String) throws -> String {
        let trimmedHex = privateKeyHex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHex.isEmpty, trimmedHex.count.isMultiple(of: 2),
              let keyMaterial = hexBytes(trimmedHex), !keyMaterial.isEmpty
        else {
            throw Error.invalidPrivateKeyHex
        }
        // CryptoJS: Utf8.parse(privateKeyHex).toString(Utf8) -> the ASCII hex string itself.
        let key = try deriveKey(from: trimmedHex)
        let plaintext = Array(password.utf8)
        let capacity = plaintext.count + kCCBlockSizeAES128
        var output = [UInt8](repeating: 0, count: capacity)
        var outputCount = 0

        let status: CCCryptorStatus = key.withUnsafeBytes { keyBuffer in
            iv.withUnsafeBytes { ivBuffer in
                plaintext.withUnsafeBytes { plainBuffer in
                    CCCrypt(
                        UInt32(kCCEncrypt),
                        UInt32(kCCAlgorithmAES),
                        UInt32(kCCOptionPKCS7Padding),
                        keyBuffer.baseAddress, key.count,
                        ivBuffer.baseAddress,
                        plainBuffer.baseAddress, plaintext.count,
                        &output, output.count,
                        &outputCount
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw Error.encryptionFailed(status) }
        return Data(output[0..<outputCount]).base64EncodedString()
    }

    private static func deriveKey(from privateKeyHexString: String) throws -> [UInt8] {
        let passBytes = Array(privateKeyHexString.utf8)
        var key = [UInt8](repeating: 0, count: keyLength)
        let status = CCKeyDerivationPBKDF(
            UInt32(kCCPBKDF2),
            passBytes, passBytes.count,
            salt, salt.count,
            UInt32(kCCPRFHmacAlgSHA1),
            iterations,
            &key, key.count
        )
        guard status == kCCSuccess else { throw Error.keyDerivationFailed(status) }
        return key
    }

    private static func hexBytes(_ hex: String) -> [UInt8]? {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(trimmed.count / 2)
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            let next = trimmed.index(index, offsetBy: 2)
            guard let byte = UInt8(trimmed[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }
}
