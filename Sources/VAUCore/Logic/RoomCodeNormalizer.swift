import Foundation

public struct NormalizedRoomQuery: Codable, Hashable, Sendable {
    public let rawInput: String
    public let canonicalCode: String
    public let buildingLetter: String?
    public let buildingID: String?
    public let floorIndex: Int?
    public let isExplicitOverride: Bool

    public init(
        rawInput: String,
        canonicalCode: String,
        buildingLetter: String? = nil,
        buildingID: String? = nil,
        floorIndex: Int? = nil,
        isExplicitOverride: Bool = false
    ) {
        self.rawInput = rawInput
        self.canonicalCode = canonicalCode
        self.buildingLetter = buildingLetter
        self.buildingID = buildingID
        self.floorIndex = floorIndex
        self.isExplicitOverride = isExplicitOverride
    }
}

public enum RoomCodeNormalizer: Sendable {
    public static func foldVietnameseDiacritics(_ text: String) -> String {
        // Foundation's stripDiacritics leaves Vietnamese D-with-stroke intact.
        let strokeFolded = text
            .replacingOccurrences(of: "Đ", with: "D")
            .replacingOccurrences(of: "đ", with: "d")
        return strokeFolded.applyingTransform(.stripDiacritics, reverse: false) ?? strokeFolded
    }

    public static func normalize(_ raw: String) -> NormalizedRoomQuery? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let trailingCampusParenPattern = #/\s*\(\s*(?:CS\s*[12]|CO\s+SO\s*[12]|CONG\s+HOA|NGUYEN\s+VAN\s+TROI)\s*\)\s*$/#
        let leadingPrefixPattern = #/^(?:PHONG\s+MAY\s+TINH|PHONG\s+THI|PHONG\s+MAY|PHONG|HOI\s+TRUONG|ROOM|PM[\s\.\-:]|P[\.\-\s:])[\s\.\-:]*/#
        let cs2CampusPrefixPattern = #/^(?:CH|CS2)([FGHK]\d+[A-Z]?)$/#
        let cs1CampusPrefixPattern = #/^(?:NVT|CS1)([ABCDE]\d+[A-Z]?)$/#
        let synthesizedRoomPattern = #/^([A-Z])(\d)\d*[A-Z]?$/#

        let upper = foldVietnameseDiacritics(trimmed).uppercased()
        let withoutTrailingParen = upper.replacing(trailingCampusParenPattern, with: "")
        let withoutPrefix = withoutTrailingParen.replacing(leadingPrefixPattern, with: "")
        var canonical = stripSeparators(from: withoutPrefix)

        guard !canonical.isEmpty else { return nil }

        if let match = canonical.wholeMatch(of: cs2CampusPrefixPattern) {
            canonical = String(match.output.1)
        } else if let match = canonical.wholeMatch(of: cs1CampusPrefixPattern) {
            canonical = String(match.output.1)
        }

        if let overridden = explicitOverride(rawInput: raw, canonicalCode: canonical) {
            return overridden
        }

        if let match = canonical.wholeMatch(of: synthesizedRoomPattern) {
            let letter = String(match.output.1)
            let floor = Int(match.output.2)
            return NormalizedRoomQuery(
                rawInput: raw,
                canonicalCode: canonical,
                buildingLetter: letter,
                buildingID: "toa\(letter)",
                floorIndex: floor,
                isExplicitOverride: false
            )
        }

        return NormalizedRoomQuery(
            rawInput: raw,
            canonicalCode: canonical
        )
    }

    /// Returns a clean user-facing room label (for example `"CHG505"` -> `"G505"`,
    /// `"Phòng A.303"` -> `"A303"`), while preserving non-room labels like `"Online"`.
    public static func displayCode(for raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        if let normalized = normalize(trimmed), normalized.buildingID != nil {
            return normalized.canonicalCode
        }
        return trimmed
    }

    private static func stripSeparators(from value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)
        for scalar in value.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private static func explicitOverride(
        rawInput: String,
        canonicalCode: String
    ) -> NormalizedRoomQuery? {
        switch canonicalCode {
        case "F100":
            // Auditorium F100 sits on ground floor of toaH in CS2, not a nonexistent toaF.
            return NormalizedRoomQuery(
                rawInput: rawInput,
                canonicalCode: "F100",
                buildingLetter: "H",
                buildingID: "toaH",
                floorIndex: 0,
                isExplicitOverride: true
            )
        case "E01":
            // Computer lab E01 sits on floor 1 of toaE despite its leading zero digit.
            return NormalizedRoomQuery(
                rawInput: rawInput,
                canonicalCode: "E01",
                buildingLetter: "E",
                buildingID: "toaE",
                floorIndex: 1,
                isExplicitOverride: true
            )
        default:
            return nil
        }
    }
}
