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

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: VAUSpacing.xs),
        count: 4
    )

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
        LazyVGrid(columns: columns, spacing: VAUSpacing.xs) {
            ForEach(items) { item in
                utilityTile(item)
            }
        }
    }

    private func utilityTile(_ item: UtilityItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        let iconColor = item.accentTone == .neutral
            ? palette.primaryInk
            : item.accentTone.foreground(in: palette)

        return Button {
            onSelect(item.route)
        } label: {
            VStack(spacing: VAUSpacing.xs) {
                ZStack {
                    RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
                        .fill(item.accentTone.background(in: palette))
                    Image(systemName: item.systemImage)
                        .font(VAUType.headline)
                        .foregroundStyle(iconColor)
                }
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)

                Text(L10n.string(item.titleKey, language: language))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .frame(minHeight: 32, alignment: .top)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, VAUSpacing.sm)
            .frame(maxWidth: .infinity)
            .background(palette.surface, in: shape)
            .overlay {
                shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
            }
        }
        .buttonStyle(.obsidianPressable)
    }
}
