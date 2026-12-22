import Testing
import VAUCore

@Suite("LocalizationCatalog")
struct LocalizationCatalogTests {
    @Test func vietnameseAndEnglishHaveCompleteKeyAndPlaceholderParity() {
        let viKeys = L10n.allKeys(for: .vi)
        let enKeys = L10n.allKeys(for: .en)

        #expect(!viKeys.isEmpty)
        #expect(viKeys == enKeys)

        for key in viKeys {
            let viValue = VietnameseStrings.table[key] ?? ""
            let enValue = EnglishStrings.table[key] ?? ""
            #expect(!viValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(L10n.placeholders(in: viValue) == L10n.placeholders(in: enValue))
        }
    }

    @Test func catalogExcludesLegacyBrandStaleVersionAndStaffDebugCopy() {
        let legacyTokens = [
            "1.0.0",
            "2025",
            "Novu",
            "Vietnam Aviation Academy",
            "simulate_session_expired",
            "app_version",
        ]
        let vaaWordPattern = #/\bVAA\b/#

        for language in AppLanguage.allCases {
            for (key, value) in L10n.table(for: language) {
                #expect(!key.hasPrefix("staff."))
                #expect(!key.hasPrefix("app_version."))
                for token in legacyTokens {
                    #expect(!value.contains(token), "Found stale token \(token) in \(key)")
                }
                #expect(value.firstMatch(of: vaaWordPattern) == nil, "Found legacy VAA brand in \(key)")
            }
        }
    }

    @Test func allStandardNewsAndAdmissionKeysExistInBothLanguages() {
        let viKeys = L10n.allKeys(for: .vi)

        for category in NewsCategory.allStandard {
            #expect(viKeys.contains(category.localizationKey))
        }
        for value in AdmissionCatalog.coreValues {
            #expect(viKeys.contains(value.titleKey))
            #expect(viKeys.contains(value.subtitleKey))
        }
        for method in AdmissionCatalog.methods {
            #expect(viKeys.contains(method.titleKey))
        }
        for program in AdmissionCatalog.programs {
            #expect(viKeys.contains(program.titleKey))
            #expect(viKeys.contains(program.subtitleKey))
        }
    }

    @Test func interpolatesNamedPlaceholdersAndFallsBackToKey() {
        let viRange = L10n.string(
            "schedule.period_range",
            language: .vi,
            arguments: ["from": "1", "to": "3"]
        )
        let enRange = L10n.string(
            "schedule.period_range",
            language: .en,
            arguments: ["from": "1", "to": "3"]
        )
        #expect(viRange == "Tiết 1 - 3")
        #expect(enRange == "Periods 1 - 3")
        #expect(L10n.string("nonexistent.key", language: .en) == "nonexistent.key")
    }
}
