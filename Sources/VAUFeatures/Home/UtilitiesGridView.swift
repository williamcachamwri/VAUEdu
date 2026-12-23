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

    public var body: some View {
        let columns = textSize >= .xxLarge || items.count < 2 ? 1 : 2
        let rows = (items.count + columns - 1) / columns
        if !items.isEmpty {
            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { row in
                    let start = row * columns
                    let end = min(start + columns, items.count)
                    HStack(spacing: columns == 2 ? 12 : 0) {
                        ForEach(items[start..<end]) { item in
                            shortcut(item)
                        }
                        if end - start < columns {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                    if row < rows - 1 {
                        HStack(spacing: 36) {
                            ForEach(0..<columns, id: \.self) { _ in
                                ObsidianDivider()
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 4)
            .background(palette.surface, in: .rect(cornerRadius: 22))
            .overlay {
                if columns == 2 { UtilitySeam() }
            }
            .vauSensoryFeedback(trigger: tap, style: .selection)
        }
    }

    private func shortcut(_ item: UtilityItem) -> some View {
        Button {
            tap += 1
            onSelect(item.route)
        } label: {
            HStack(spacing: 10) {
                UtilityMark(item: item)
                    .frame(width: 27, height: 27)
                    .accessibilityHidden(true)
                Text(L10n.string(item.titleKey, language: language))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryInk)
                    .allowsTightening(true)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(UtilityPress())
        .accessibilityIdentifier("home.utility.\(item.id)")
    }
}

private struct UtilityPress: ButtonStyle {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(palette.subtleBlueFill)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .animation(reduceMotion ? nil : VAUAnimation.press, value: configuration.isPressed)
    }
}

private struct UtilitySeam: View {
    @Environment(\.vauPalette) private var palette

    var body: some View {
        let cutout = palette.canvas
        let line = palette.secondaryInk.opacity(0.38)
        Canvas { context, size in
            let x = size.width / 2
            var path = Path()
            path.move(to: CGPoint(x: x, y: 12))
            path.addLine(to: CGPoint(x: x, y: size.height - 12))
            context.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            for y in [CGFloat.zero, size.height] {
                context.fill(Path(ellipseIn: CGRect(x: x - 7, y: y - 7, width: 14, height: 14)),
                             with: .color(cutout))
            }
        }
        .overlay {
            Image(systemName: "airplane")
                .font(.system(size: 15, weight: .medium))
                .rotationEffect(.degrees(-90))
                .foregroundStyle(palette.secondaryInk)
                .frame(width: 20, height: 30)
                .background(palette.surface)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
