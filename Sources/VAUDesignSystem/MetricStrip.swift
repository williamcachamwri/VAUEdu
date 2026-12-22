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
                .vauTextStyle(.code)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .allowsTightening(true)

            Text(item.value)
                .vauTextStyle(compact ? .metric : .metricLarge)
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .allowsTightening(true)
                .contentTransition(.numericText())
                .padding(.vertical, compact ? 0 : 3)

            if let detail = item.detail, !detail.isEmpty {
                Text(detail)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .allowsTightening(true)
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
                ViewThatFits(in: .horizontal) {
                    dividedHorizontalRow(compactTiles: compact)
                    dividedHorizontalRow(compactTiles: true)
                    dividedTwoColumnMatrix
                }
            }
        case .tiles:
            ViewThatFits(in: .horizontal) {
                tilesHorizontalRow(compactTiles: compact, spacing: VAUSpacing.xs)
                tilesHorizontalRow(compactTiles: true, spacing: 6)
                tilesTwoColumnGrid
            }
        }
    }

    private func dividedHorizontalRow(compactTiles: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    ObsidianDivider(axis: .vertical)
                        .padding(.vertical, VAUSpacing.xxs)
                }
                MetricTile(item: item, compact: compactTiles, framed: false)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var dividedTwoColumnMatrix: some View {
        let rowStarts = Array(stride(from: 0, to: items.count, by: 2))
        return VStack(spacing: 0) {
            ForEach(Array(rowStarts.enumerated()), id: \.offset) { rowOffset, startIndex in
                if rowOffset > 0 {
                    ObsidianDivider()
                        .padding(.vertical, VAUSpacing.xs)
                }
                HStack(spacing: 0) {
                    MetricTile(item: items[startIndex], compact: true, framed: false)
                    if startIndex + 1 < items.count {
                        ObsidianDivider(axis: .vertical)
                            .padding(.vertical, VAUSpacing.xxs)
                        MetricTile(item: items[startIndex + 1], compact: true, framed: false)
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tilesHorizontalRow(compactTiles: Bool, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(items) { item in
                MetricTile(item: item, compact: compactTiles, framed: true)
            }
        }
    }

    private var tilesTwoColumnGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: VAUSpacing.xs),
            GridItem(.flexible(), spacing: VAUSpacing.xs),
        ]
        return LazyVGrid(columns: columns, spacing: VAUSpacing.xs) {
            ForEach(items) { item in
                MetricTile(item: item, compact: true, framed: true)
            }
        }
    }
}
