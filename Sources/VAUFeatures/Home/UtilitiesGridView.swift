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
            systemImage: "chart.bar.fill",
            route: .grades,
            accentTone: .blue
        ),
        UtilityItem(
            id: "attendance",
            titleKey: "home.utility_attendance",
            systemImage: "checkmark.circle.fill",
            route: .attendance,
            accentTone: .success
        ),
        UtilityItem(
            id: "tuition",
            titleKey: "home.utility_tuition",
            systemImage: "creditcard.fill",
            route: .tuition,
            accentTone: .warning
        ),
        UtilityItem(
            id: "campus-map",
            titleKey: "home.utility_campus_map",
            systemImage: "map.fill",
            route: .campusMap(focusRoom: nil),
            accentTone: .copper
        ),
        UtilityItem(
            id: "library",
            titleKey: "home.utility_library",
            systemImage: "books.vertical.fill",
            route: .library,
            accentTone: .copper
        ),
        UtilityItem(
            id: "news",
            titleKey: "home.utility_news",
            systemImage: "newspaper.fill",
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
            systemImage: "graduationcap.fill",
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

    @Environment(\.dynamicTypeSize) private var textSize

    @State private var tap = 0

    private func tint(_ item: UtilityItem) -> Color {
        switch item.id {
        case "attendance": .green
        case "tuition": .indigo
        case "campus-map": .teal
        case "library": .orange
        case "training-days": .pink
        case "portals": palette.primaryInk
        default: palette.accentBlue
        }
    }

    public var body: some View {
        let count = textSize.isAccessibilitySize ? 2 : 4
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6), count: count)
        LazyVGrid(columns: columns, alignment: .center, spacing: 18) {
            ForEach(items) { item in
                Button {
                    tap += 1
                    onSelect(item.route)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 23, weight: .medium))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(tint(item))
                            .frame(width: 54, height: 54)
                            #if os(iOS)
                            .glassEffect(.regular.tint(tint(item).opacity(0.09)).interactive(),
                                         in: .rect(cornerRadius: 18))
                            #else
                            .background(tint(item).opacity(0.12), in: .rect(cornerRadius: 18))
                            #endif
                            .accessibilityHidden(true)
                        Text(L10n.string(item.titleKey, language: language))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 94, alignment: .top)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .vauSensoryFeedback(trigger: tap, style: .selection)
    }
}
