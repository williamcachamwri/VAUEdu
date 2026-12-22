import SwiftUI

nonisolated public struct MetricTileItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let value: String
    public let detail: String?
    public let tone: StatusPillTone

    public init(
        id: String? = nil,
        label: String,
        value: String,
        detail: String? = nil,
        tone: StatusPillTone = .neutral
    ) {
        self.id = id ?? label
        self.label = label
        self.value = value
        self.detail = detail
        self.tone = tone
    }
}

public struct MetricTile: View {
    @Environment(\.vauPalette) private var palette
    private let item: MetricTileItem
    private let compact: Bool
    private let framed: Bool
    private let elevated: Bool

    public init(
        item: MetricTileItem,
        compact: Bool = false,
        framed: Bool = true,
        elevated: Bool = false
    ) {
        self.item = item
        self.compact = compact
        self.framed = framed
        self.elevated = elevated
    }

    public init(
        label: String,
        value: String,
        detail: String? = nil,
        tone: StatusPillTone = .neutral,
        compact: Bool = false,
        framed: Bool = true,
        elevated: Bool = false
    ) {
        self.init(
            item: MetricTileItem(label: label, value: value, detail: detail, tone: tone),
            compact: compact,
            framed: framed,
            elevated: elevated
        )
    }

    public var body: some View {
        if framed {
            ObsidianCard(
                padding: compact ? VAUSpacing.sm : VAUSpacing.md,
                cornerRadius: VAURadius.control,
                elevated: elevated
            ) {
                tileContent
            }
        } else {
            tileContent
                .padding(.horizontal, VAUSpacing.xs)
                .padding(.vertical, VAUSpacing.xxs)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var valueColor: Color {
        item.tone == .neutral ? palette.primaryInk : item.tone.foreground(in: palette)
    }

    private var tileContent: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
            Text(item.label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)

            Text(item.value)
                .vauTextStyle(compact ? .metric : .metricLarge)
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if let detail = item.detail, !detail.isEmpty {
                Text(detail)
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

public struct MetricStrip: View {
    public enum Style: Equatable, Hashable, Sendable {
        case dividedCard
        case tiles
    }

    private let items: [MetricTileItem]
    private let style: Style
    private let compact: Bool

    public init(
        items: [MetricTileItem],
        style: Style = .dividedCard,
        compact: Bool = false
    ) {
        self.items = items
        self.style = style
        self.compact = compact
    }

    public var body: some View {
        switch style {
        case .dividedCard:
            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            ObsidianDivider(axis: .vertical)
                                .padding(.vertical, VAUSpacing.xxs)
                        }
                        MetricTile(item: item, compact: compact, framed: false)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        case .tiles:
            HStack(spacing: VAUSpacing.xs) {
                ForEach(items) { item in
                    MetricTile(item: item, compact: compact, framed: true)
                }
            }
        }
    }
}
