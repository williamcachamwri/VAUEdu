import SwiftUI
import VAUCore
import VAUDesignSystem

public struct UtilitiesGridView: View {
    public struct UtilityItem: Identifiable, Hashable, Sendable {
        public let id: String
        public let titleKey: String
        public let systemImage: String
        public let route: AppRoute
        public let accentTone: StatusPillTone

        public init(
            id: String,
            titleKey: String,
            systemImage: String,
            route: AppRoute,
            accentTone: StatusPillTone = .blue
        ) {
            self.id = id
            self.titleKey = titleKey
            self.systemImage = systemImage
            self.route = route
            self.accentTone = accentTone
        }
    }

    public static let defaultItems: [UtilityItem] = [
        UtilityItem(
            id: "grades",
            titleKey: "home.utility_grades",
            systemImage: "chart.bar.doc.horizontal",
            route: .grades,
            accentTone: .blue
        ),
        UtilityItem(
            id: "attendance",
            titleKey: "home.utility_attendance",
            systemImage: "checkmark.circle",
            route: .attendance,
            accentTone: .success
        ),
        UtilityItem(
            id: "tuition",
            titleKey: "home.utility_tuition",
            systemImage: "creditcard",
            route: .tuition,
            accentTone: .warning
        ),
        UtilityItem(
            id: "campus-map",
            titleKey: "home.utility_campus_map",
            systemImage: "map",
            route: .campusMap(focusRoom: nil),
            accentTone: .copper
        ),
        UtilityItem(
            id: "library",
            titleKey: "home.utility_library",
            systemImage: "books.vertical",
            route: .library,
            accentTone: .copper
        ),
        UtilityItem(
            id: "news",
            titleKey: "home.utility_news",
            systemImage: "newspaper",
            route: .news,
            accentTone: .blue
        ),
        UtilityItem(
            id: "training-days",
            titleKey: "home.utility_training_days",
            systemImage: "rosette",
            route: .webPortal(.trainingDays),
            accentTone: .neutral
        ),
        UtilityItem(
            id: "portals",
            titleKey: "home.utility_portals",
            systemImage: "graduationcap",
            route: .admissionsDirectory,
            accentTone: .neutral
        ),
    ]

    @Environment(\.vauPalette) private var palette
    private let items: [UtilityItem]
    private let language: AppLanguage
    private let onSelect: (AppRoute) -> Void

    public init(
        items: [UtilityItem] = Self.defaultItems,
        language: AppLanguage,
        onSelect: @escaping (AppRoute) -> Void
    ) {
        self.items = items
        self.language = language
        self.onSelect = onSelect
    }

    public var body: some View {
        let rowStarts = Array(stride(from: 0, to: items.count, by: 2))

        ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
            VStack(spacing: 0) {
                ForEach(Array(rowStarts.enumerated()), id: \.offset) { rowOffset, startIndex in
                    if rowOffset > 0 {
                        ObsidianDivider()
                    }

                    HStack(spacing: 0) {
                        commandCell(items[startIndex])

                        ObsidianDivider(axis: .vertical)

                        if startIndex + 1 < items.count {
                            commandCell(items[startIndex + 1])
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func commandCell(_ item: UtilityItem) -> some View {
        let iconTint = item.accentTone == .copper ? palette.accentCopper : palette.primaryInk

        return Button {
            onSelect(item.route)
        } label: {
            HStack(alignment: .center, spacing: VAUSpacing.xs) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(iconTint)
                    .frame(width: 22, alignment: .center)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string(item.titleKey, language: language))
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)
                        .allowsTightening(true)

                    Text(microHint(for: item))
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .allowsTightening(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.tertiaryInk)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, VAUSpacing.sm)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
    }

    private func microHint(for item: UtilityItem) -> String {
        switch item.id {
        case "grades":
            return "GPA · 4.0"
        case "attendance":
            return language == .en ? "SESSIONS" : "CHUYÊN CẦN"
        case "tuition":
            return language == .en ? "EXTEND" : "GIA HẠN"
        case "campus-map":
            return "CS1 · CS2"
        case "library":
            return "PDF · ISBN"
        case "news":
            return language == .en ? "VAU FEED" : "THÔNG BÁO"
        case "training-days":
            return language == .en ? "CREDITS" : "RÈN LUYỆN"
        case "portals":
            return "VAU · 2026"
        default:
            return "VAU"
        }
    }
}
