import Foundation

public enum L10n: Sendable {
    public static func table(for language: AppLanguage) -> [String: String] {
        switch language {
        case .vi: VietnameseStrings.table
        case .en: EnglishStrings.table
        }
    }

    public static func allKeys(for language: AppLanguage) -> Set<String> {
        Set(table(for: language).keys)
    }

    public static func string(
        _ key: String,
        language: AppLanguage,
        arguments: [String: String] = [:]
    ) -> String {
        let template = table(for: language)[key] ?? VietnameseStrings.table[key] ?? key
        guard !arguments.isEmpty else { return template }

        var output = template
        for (name, value) in arguments {
            output = output.replacingOccurrences(of: "{\(name)}", with: value)
        }
        return output
    }

    public static func placeholders(in template: String) -> Set<String> {
        let pattern = #/\{([a-zA-Z0-9_]+)\}/#
        var names: Set<String> = []
        for match in template.matches(of: pattern) {
            names.insert(String(match.output.1))
        }
        return names
    }
}
