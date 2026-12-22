import Foundation

public enum BFFDecodeError: Error, LocalizedError, Equatable, Sendable {
    case emptyPayload
    case serverRejected(statusCode: Int?, message: String)
    case missingDataField
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "Empty response payload from server"
        case let .serverRejected(statusCode, message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = trimmed.isEmpty ? "Request rejected by server" : trimmed
            if let statusCode {
                return "Server rejected request (HTTP \(statusCode)): \(detail)"
            }
            return "Server rejected request: \(detail)"
        case .missingDataField:
            return "Response payload is missing data"
        case let .decodingFailed(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Failed to decode server response" : "Failed to decode server response: \(trimmed)"
        }
    }
}

public enum FlexibleDateParser: Sendable {
    private static let vietnamTimeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt

    public static func parse(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let isoFractional = parseISO8601(trimmed, fractionalSeconds: true) {
            return isoFractional
        }
        if let isoStandard = parseISO8601(trimmed, fractionalSeconds: false) {
            return isoStandard
        }
        if let localISO = parseLocalISO(trimmed) {
            return localISO
        }
        if let vietnamese = parseVietnameseDate(trimmed) {
            return vietnamese
        }
        if let numeric = Double(trimmed) {
            return dateFromEpoch(numeric)
        }
        return nil
    }

    public static func dateFromEpoch(_ rawValue: Double) -> Date {
        // Epoch values above 1e12 represent milliseconds rather than seconds.
        let seconds = abs(rawValue) > 1_000_000_000_000 ? rawValue / 1000.0 : rawValue
        return Date(timeIntervalSince1970: seconds)
    }

    private static func parseISO8601(_ value: String, fractionalSeconds: Bool) -> Date? {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: fractionalSeconds)
        return try? style.parse(value)
    }

    private static func parseLocalISO(_ value: String) -> Date? {
        let normalized = value.replacingOccurrences(of: "T", with: " ")
        let parts = normalized.split(separator: " ")
        guard !parts.isEmpty else { return nil }

        let dateSegments = parts[0].split(separator: "-")
        guard dateSegments.count == 3,
              let year = Int(dateSegments[0]),
              let month = Int(dateSegments[1]),
              let day = Int(dateSegments[2])
        else {
            return nil
        }

        let (hour, minute, second) = parts.count >= 2
            ? parseTimeComponents(String(parts[1])) ?? (0, 0, 0)
            : (0, 0, 0)

        return makeDate(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
    }

    private static func parseVietnameseDate(_ value: String) -> Date? {
        let parts = value.split(separator: " ")
        guard !parts.isEmpty else { return nil }

        let dateSegments = parts[0].split(separator: "/")
        guard dateSegments.count == 3,
              let day = Int(dateSegments[0]),
              let month = Int(dateSegments[1]),
              let year = Int(dateSegments[2]),
              year >= 1900
        else {
            return nil
        }

        let (hour, minute, second) = parts.count >= 2
            ? parseTimeComponents(String(parts[1])) ?? (0, 0, 0)
            : (0, 0, 0)

        return makeDate(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
    }

    private static func parseTimeComponents(_ raw: String) -> (Int, Int, Int)? {
        let clean = raw.split(separator: ".").first.map(String.init) ?? raw
        let segments = clean.split(separator: ":")
        guard segments.count >= 2,
              let hour = Int(segments[0]),
              let minute = Int(segments[1])
        else {
            return nil
        }
        let second = segments.count >= 3 ? (Int(segments[2]) ?? 0) : 0
        return (hour, minute, second)
    }

    private static func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int
    ) -> Date? {
        guard (1...12).contains(month),
              (1...31).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second)
        else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vietnamTimeZone
        return calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute,
                second: second
            )
        )
    }
}

public struct FlexibleDouble: Decodable, Hashable, Sendable {
    public let value: Double

    public init(_ value: Double) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self.value = number
            return
        }
        if let integer = try? container.decode(Int.self) {
            self.value = Double(integer)
            return
        }
        if let text = try? container.decode(String.self),
           let parsed = Self.parse(text)
        {
            self.value = parsed
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected numeric or string-encoded decimal value"
        )
    }

    public static func parse(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = Double(trimmed) {
            return direct
        }
        if trimmed.contains(","), !trimmed.contains(".") {
            return Double(trimmed.replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }
}

public struct FlexibleInt: Decodable, Hashable, Sendable {
    public let value: Int

    public init(_ value: Int) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let integer = try? container.decode(Int.self) {
            self.value = integer
            return
        }
        if let number = try? container.decode(Double.self), number.rounded() == number {
            self.value = Int(number)
            return
        }
        if let text = try? container.decode(String.self) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let integer = Int(trimmed) {
                self.value = integer
                return
            }
            if let number = FlexibleDouble.parse(trimmed), number.rounded() == number {
                self.value = Int(number)
                return
            }
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected integer or string-encoded integer value"
        )
    }
}

public struct FlexibleBool: Decodable, Hashable, Sendable {
    public let value: Bool

    public init(_ value: Bool) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let boolean = try? container.decode(Bool.self) {
            self.value = boolean
            return
        }
        if let integer = try? container.decode(Int.self) {
            self.value = integer != 0
            return
        }
        if let text = try? container.decode(String.self),
           let parsed = Self.parse(text)
        {
            self.value = parsed
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected boolean value"
        )
    }

    public static func parse(_ raw: String) -> Bool? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes":
            true
        case "false", "0", "no":
            false
        default:
            nil
        }
    }
}

public struct FlexibleDate: Decodable, Hashable, Sendable {
    public let value: Date

    public init(_ value: Date) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self),
           let parsed = FlexibleDateParser.parse(text)
        {
            self.value = parsed
            return
        }
        if let number = try? container.decode(Double.self) {
            self.value = FlexibleDateParser.dateFromEpoch(number)
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unrecognized date format"
        )
    }
}

public enum BFFEnvelopeDecoder: Sendable {
    private static let envelopeDataKeys = ["data", "result", "payload", "response"]
    private static let envelopeMarkerKeys: Set<String> = [
        "statusCode", "status_code", "success", "isSuccess", "message", "error", "errorMessage",
    ]

    public static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { singleDecoder in
            let container = try singleDecoder.singleValueContainer()
            if let text = try? container.decode(String.self),
               let date = FlexibleDateParser.parse(text)
            {
                return date
            }
            if let number = try? container.decode(Double.self) {
                return FlexibleDateParser.dateFromEpoch(number)
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported BFF date value"
            )
        }
        return decoder
    }

    public static func unwrapPayloadObject(from rawData: Data) throws -> (payload: Any, wasWrapped: Bool) {
        guard !rawData.isEmpty else {
            throw BFFDecodeError.emptyPayload
        }

        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: rawData, options: [.fragmentsAllowed])
        } catch {
            throw BFFDecodeError.decodingFailed(error.localizedDescription)
        }

        guard let dictionary = root as? [String: Any] else {
            return (root, false)
        }

        if let success = JSONExtract.bool(dictionary, keys: ["success", "isSuccess"]), !success {
            let statusCode = JSONExtract.int(dictionary, keys: ["statusCode", "status_code"])
            let message = JSONExtract.string(dictionary, keys: ["message", "errorMessage", "error"])
                ?? "Request rejected by server"
            throw BFFDecodeError.serverRejected(statusCode: statusCode, message: message)
        }

        let hasEnvelopeMarker = !envelopeMarkerKeys.isDisjoint(with: dictionary.keys)
        for key in envelopeDataKeys {
            guard let candidate = dictionary[key] else { continue }
            if candidate is NSNull {
                if hasEnvelopeMarker {
                    throw BFFDecodeError.missingDataField
                }
                continue
            }
            // Only unwrap bare objects when the container looks like an envelope.
            if hasEnvelopeMarker || dictionary.count <= 2 {
                return (candidate, true)
            }
        }

        return (dictionary, false)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from rawData: Data) throws -> T {
        let (unwrapped, wasWrapped) = try unwrapPayloadObject(from: rawData)
        let decoder = makeJSONDecoder()

        let candidateData: Data
        do {
            candidateData = wasWrapped
                ? try JSONSerialization.data(withJSONObject: unwrapped, options: [.fragmentsAllowed])
                : rawData
        } catch {
            throw BFFDecodeError.decodingFailed(error.localizedDescription)
        }

        do {
            return try decoder.decode(type, from: candidateData)
        } catch let unwrappedError {
            // If an un-marked root object happened to contain a field named "data"/"result", retry root.
            if wasWrapped, !containsEnvelopeMarker(in: rawData),
               let fallback = try? decoder.decode(type, from: rawData)
            {
                return fallback
            }
            throw BFFDecodeError.decodingFailed(unwrappedError.localizedDescription)
        }
    }

    private static func containsEnvelopeMarker(in rawData: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
            return false
        }
        return !envelopeMarkerKeys.isDisjoint(with: root.keys)
    }
}

/// Shared multi-alias JSON extractors for live VAU endpoints mixing Vietnamese and English keys.
enum JSONExtract {
    // On Darwin, Foundation bridges NSNumber(0/1) to Bool, so `raw is Bool` falsely matches integers 0 and 1.
    private static func isJSONBoolean(_ raw: Any) -> Bool {
        guard let number = raw as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    static func string(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull), !isJSONBoolean(raw) else { continue }
            if let text = raw as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            } else if let number = raw as? NSNumber {
                let text = number.stringValue
                if !text.isEmpty { return text }
            }
        }
        return nil
    }

    static func double(_ dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull), !isJSONBoolean(raw) else { continue }
            if let value = raw as? Double { return value }
            if let value = raw as? Int { return Double(value) }
            if let number = raw as? NSNumber { return number.doubleValue }
            if let text = raw as? String, let parsed = FlexibleDouble.parse(text) {
                return parsed
            }
        }
        return nil
    }

    static func int(_ dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull), !isJSONBoolean(raw) else { continue }
            if let value = raw as? Int { return value }
            if let value = raw as? Double, value.rounded() == value { return Int(value) }
            if let number = raw as? NSNumber { return number.intValue }
            if let text = raw as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let integer = Int(trimmed) { return integer }
                if let dbl = FlexibleDouble.parse(trimmed), dbl.rounded() == dbl {
                    return Int(dbl)
                }
            }
        }
        return nil
    }

    static func bool(_ dict: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull) else { continue }
            if isJSONBoolean(raw), let number = raw as? NSNumber { return number.boolValue }
            if let value = raw as? Int { return value != 0 }
            if let text = raw as? String, let parsed = FlexibleBool.parse(text) {
                return parsed
            }
        }
        return nil
    }

    static func date(_ dict: [String: Any], keys: [String]) -> Date? {
        for key in keys {
            guard let raw = dict[key], !(raw is NSNull) else { continue }
            if let text = raw as? String, let parsed = FlexibleDateParser.parse(text) {
                return parsed
            }
            if let number = raw as? Double {
                return FlexibleDateParser.dateFromEpoch(number)
            }
            if let integer = raw as? Int {
                return FlexibleDateParser.dateFromEpoch(Double(integer))
            }
        }
        return nil
    }

    static func object(_ dict: [String: Any], keys: [String]) -> [String: Any]? {
        for key in keys {
            if let nested = dict[key] as? [String: Any] {
                return nested
            }
        }
        return nil
    }

    static func objectArray(_ dict: [String: Any], keys: [String]) -> [[String: Any]]? {
        for key in keys {
            if let array = dict[key] as? [[String: Any]] {
                return array
            }
        }
        return nil
    }
}
