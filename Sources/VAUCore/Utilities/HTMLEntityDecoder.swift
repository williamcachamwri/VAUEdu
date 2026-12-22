import Foundation

/// Pure-Swift HTML entity decoder covering Vietnamese / Latin-1 named entities,
/// common typography entities, and decimal/hexadecimal numeric character references.
public enum HTMLEntityDecoder: Sendable {
    private static let namedEntities: [String: String] = [
        // Core XML / whitespace
        "nbsp": " ",
        "ensp": " ",
        "emsp": " ",
        "thinsp": " ",
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        // Typography & punctuation
        "ndash": "–",
        "mdash": "—",
        "lsquo": "‘",
        "rsquo": "’",
        "sbquo": "‚",
        "ldquo": "“",
        "rdquo": "”",
        "bdquo": "„",
        "laquo": "«",
        "raquo": "»",
        "hellip": "…",
        "bull": "•",
        "middot": "·",
        "times": "×",
        "divide": "÷",
        "plusmn": "±",
        "deg": "°",
        "copy": "©",
        "reg": "®",
        "trade": "™",
        "sect": "§",
        "para": "¶",
        "euro": "€",
        "pound": "£",
        "yen": "¥",
        "cent": "¢",
        // Latin-1 / Vietnamese accented letters
        "agrave": "à", "Agrave": "À",
        "aacute": "á", "Aacute": "Á",
        "acirc": "â", "Acirc": "Â",
        "atilde": "ã", "Atilde": "Ã",
        "auml": "ä", "Auml": "Ä",
        "aring": "å", "Aring": "Å",
        "aelig": "æ", "AElig": "Æ",
        "ccedil": "ç", "Ccedil": "Ç",
        "egrave": "è", "Egrave": "È",
        "eacute": "é", "Eacute": "É",
        "ecirc": "ê", "Ecirc": "Ê",
        "euml": "ë", "Euml": "Ë",
        "igrave": "ì", "Igrave": "Ì",
        "iacute": "í", "Iacute": "Í",
        "icirc": "î", "Icirc": "Î",
        "iuml": "ï", "Iuml": "Ï",
        "eth": "ð", "ETH": "Ð",
        "ntilde": "ñ", "Ntilde": "Ñ",
        "ograve": "ò", "Ograve": "Ò",
        "oacute": "ó", "Oacute": "Ó",
        "ocirc": "ô", "Ocirc": "Ô",
        "otilde": "õ", "Otilde": "Õ",
        "ouml": "ö", "Ouml": "Ö",
        "oslash": "ø", "Oslash": "Ø",
        "ugrave": "ù", "Ugrave": "Ù",
        "uacute": "ú", "Uacute": "Ú",
        "ucirc": "û", "Ucirc": "Û",
        "uuml": "ü", "Uuml": "Ü",
        "yacute": "ý", "Yacute": "Ý",
        "yuml": "ÿ", "Yuml": "Ÿ",
        "scaron": "š", "Scaron": "Š",
        "oelig": "œ", "OElig": "Œ",
    ]

    /// Decodes HTML entities, performing up to 2 passes to recover double-encoded CMS strings (e.g. `&amp;ocirc;`).
    public static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let first = decodeOnce(text)
        if first != text, first.contains("&") {
            return decodeOnce(first)
        }
        return first
    }

    private static func decodeOnce(_ text: String) -> String {
        let pattern = #/&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);/#
        var result = ""
        result.reserveCapacity(text.count)
        var cursor = text.startIndex

        for match in text.matches(of: pattern) {
            result.append(contentsOf: text[cursor..<match.range.lowerBound])
            let token = String(match.output.1)
            if let decoded = decodeSingle(token) {
                result.append(decoded)
            } else {
                result.append(contentsOf: text[match.range])
            }
            cursor = match.range.upperBound
        }

        result.append(contentsOf: text[cursor..<text.endIndex])
        return result
    }

    private static func decodeSingle(_ token: String) -> String? {
        if token.hasPrefix("#x") || token.hasPrefix("#X") {
            guard let codePoint = UInt32(token.dropFirst(2), radix: 16),
                  let scalar = UnicodeScalar(codePoint)
            else {
                return nil
            }
            return String(scalar)
        }
        if token.hasPrefix("#") {
            guard let codePoint = UInt32(token.dropFirst(), radix: 10),
                  let scalar = UnicodeScalar(codePoint)
            else {
                return nil
            }
            return String(scalar)
        }
        return namedEntities[token]
    }
}
