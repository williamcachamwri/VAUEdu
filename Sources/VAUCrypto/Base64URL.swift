import Foundation

public enum Base64URL: Sendable {
    public static func encode(_ data: Data, padded: Bool = false) -> String {
        var encoded = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        if !padded {
            encoded = encoded.replacingOccurrences(of: "=", with: "")
        }
        return encoded
    }

    public static func decode(_ encoded: String) -> Data? {
        let trimmed = encoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let standard = trimmed
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        return decodeNormalizedStandardBase64(standard)
    }

    /// Decodes standard base64 first and falls back to base64url, matching vau.ipa key loading.
    public static func decodeStandardOrURL(_ encoded: String) -> Data? {
        let trimmed = encoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let standard = decodeNormalizedStandardBase64(trimmed) {
            return standard
        }
        return decode(trimmed)
    }

    private static func decodeNormalizedStandardBase64(_ raw: String) -> Data? {
        let stripped = raw.replacingOccurrences(of: "=", with: "")
        let remainder = stripped.count % 4
        guard remainder != 1 else { return nil }

        let paddingCount = remainder == 0 ? 0 : 4 - remainder
        let normalized = stripped + String(repeating: "=", count: paddingCount)
        return Data(base64Encoded: normalized)
    }
}
