import CryptoKit
import Foundation

public enum AdmissionEncryptionError: Error, LocalizedError, Equatable, Sendable {
    case emptyStudentCode
    case invalidKeyEncoding
    case invalidKeyLength(actual: Int, expected: Int)
    case invalidNonceLength(actual: Int, expected: Int)
    case invalidCiphertextEncoding
    case malformedPayload
    case encryptionFailed
    case decryptionFailed
    case invalidPlaintextUTF8

    public var errorDescription: String? {
        switch self {
        case .emptyStudentCode: "Missing student code"
        case .invalidKeyEncoding: "Invalid AES key encoding"
        case let .invalidKeyLength(actual, expected): "Invalid AES key length (\(actual), expected \(expected))"
        case let .invalidNonceLength(actual, expected): "Invalid AES-GCM nonce length (\(actual), expected \(expected))"
        case .invalidCiphertextEncoding: "Invalid ciphertext encoding"
        case .malformedPayload: "Malformed encrypted payload"
        case .encryptionFailed: "Failed to encrypt admission code"
        case .decryptionFailed: "Failed to decrypt admission code"
        case .invalidPlaintextUTF8: "Decrypted payload is not valid UTF-8"
        }
    }
}

public enum AdmissionEncryptor: Sendable {
    public static let requiredKeyByteCount = 32
    public static let requiredNonceByteCount = 12
    public static let authenticationTagByteCount = 16

    public static func decodeKey(_ rawKey: String) throws -> SymmetricKey {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let keyData = Base64URL.decodeStandardOrURL(trimmed) else {
            throw AdmissionEncryptionError.invalidKeyEncoding
        }
        guard keyData.count == requiredKeyByteCount else {
            throw AdmissionEncryptionError.invalidKeyLength(
                actual: keyData.count,
                expected: requiredKeyByteCount
            )
        }
        return SymmetricKey(data: keyData)
    }

    /// Encrypts raw UTF-8 trimmed studentCode using AES-256-GCM with empty AAD,
    /// outputting unpadded base64url(nonce(12) || ciphertext || mac(16)).
    public static func encrypt(
        studentCode: String,
        base64Key: String,
        nonce: Data? = nil
    ) throws -> String {
        let trimmedCode = studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty else {
            throw AdmissionEncryptionError.emptyStudentCode
        }

        let key = try decodeKey(base64Key)
        let nonceBytes = try resolveNonceBytes(nonce)

        do {
            let gcmNonce = try AES.GCM.Nonce(data: nonceBytes)
            let sealed = try AES.GCM.seal(
                Data(trimmedCode.utf8),
                using: key,
                nonce: gcmNonce,
                authenticating: Data()
            )
            guard let combined = sealed.combined else {
                throw AdmissionEncryptionError.encryptionFailed
            }
            return Base64URL.encode(combined, padded: false)
        } catch let error as AdmissionEncryptionError {
            throw error
        } catch {
            throw AdmissionEncryptionError.encryptionFailed
        }
    }

    public static func decrypt(
        token: String,
        base64Key: String
    ) throws -> String {
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty, let combined = Base64URL.decode(trimmedToken) else {
            throw AdmissionEncryptionError.invalidCiphertextEncoding
        }

        let minimumBytes = requiredNonceByteCount + authenticationTagByteCount + 1
        guard combined.count >= minimumBytes else {
            throw AdmissionEncryptionError.malformedPayload
        }

        let key = try decodeKey(base64Key)

        let plaintext: Data
        do {
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            plaintext = try AES.GCM.open(sealedBox, using: key, authenticating: Data())
        } catch {
            throw AdmissionEncryptionError.decryptionFailed
        }

        guard let decoded = String(data: plaintext, encoding: .utf8) else {
            throw AdmissionEncryptionError.invalidPlaintextUTF8
        }
        return decoded
    }

    private static func resolveNonceBytes(_ provided: Data?) throws -> Data {
        if let provided {
            guard provided.count == requiredNonceByteCount else {
                throw AdmissionEncryptionError.invalidNonceLength(
                    actual: provided.count,
                    expected: requiredNonceByteCount
                )
            }
            return provided
        }

        do {
            return try PKCEGenerator.randomBytes(count: requiredNonceByteCount)
        } catch {
            throw AdmissionEncryptionError.encryptionFailed
        }
    }
}
