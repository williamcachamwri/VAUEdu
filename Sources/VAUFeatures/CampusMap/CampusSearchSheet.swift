import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUMapEngine

public struct CampusSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.vauPalette) private var palette

    @Bindable private var controller: CampusMapController
    private let language: AppLanguage

    @State private var filterHapticTick = 0

    public init(controller: CampusMapController, language: AppLanguage = .vi) {
        self.controller = controller
        self.language = language
    }

    public var body: some View {
        let results = controller.searchResults

        NavigationStack {
            VStack(spacing: 0) {
                categoryFilterBar
                    .padding(.vertical, VAUSpacing.xs)

                ObsidianDivider()

                ScrollView {
                    if results.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "magnifyingglass",
                            title: L10n.string("common.no_data", language: language),
                            message: L10n.string("map.search_hint", language: language)
                        )
                    } else {
                        LazyVStack(spacing: VAUSpacing.xs) {
                            ForEach(results) { result in
                                resultRow(result)
                            }
                        }
                        .padding(.horizontal, VAUSpacing.screenHorizontal)
                        .padding(.vertical, VAUSpacing.sm)
                    }
                }
            }
            .background(palette.canvas)
            .navigationTitle(L10n.string("common.search", language: language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(
                text: $controller.searchQuery,
                prompt: Text(L10n.string("map.search_hint", language: language))
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                }
            }
        }
        .vauSensoryFeedback(trigger: filterHapticTick, style: .selection)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(MapCategory.allCases) { category in
                    let isActive = controller.categoryFilters.contains(category)
                    let shape = Capsule()
                    Button {
                        filterHapticTick += 1
                        controller.toggleCategory(category)
                    } label: {
                        HStack(spacing: VAUSpacing.xxs) {
                            Image(systemName: symbolName(for: category))
                                .font(VAUType.footnoteMedium)
                            Text(shortCategoryTitle(category))
                                .vauTextStyle(.footnoteMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .allowsTightening(true)
                        }
                        .foregroundStyle(isActive ? palette.accentBlue : palette.secondaryInk)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 7)
                        .background(isActive ? palette.subtleBlueFill : palette.surface, in: shape)
                        .overlay {
                            shape.strokeBorder(
                                isActive ? palette.accentBlue.opacity(0.32) : palette.hairline,
                                lineWidth: VAURadius.hairline
                            )
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
        }
    }

    private func resultRow(_ result: MapSearchResult) -> some View {
        Button {
            controller.select(result.selection)
            dismiss()
        } label: {
            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                HStack(spacing: VAUSpacing.sm) {
                    Text(result.badgeCode)
                        .vauTextStyle(.code)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(badgeTone(for: result).foreground(in: palette))
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 6)
                        .frame(minWidth: 52)
                        .background(
                            badgeTone(for: result).background(in: palette),
                            in: RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
                        )
                        .fixedSize(horizontal: true, vertical: false)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.title)
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text(language == .en ? result.subtitleEN : result.subtitleVI)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Spacer(minLength: VAUSpacing.xs)

                    StatusPill(result.campus == .cs1 ? "CS1" : "CS2", tone: .neutral, compact: true)

                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private func shortCategoryTitle(_ category: MapCategory) -> String {
        switch (category, language) {
        case (.department, .vi): "Văn phòng"
        case (.department, .en): "Offices"
        case (.lab, .vi): "Phòng máy"
        case (.lab, .en): "Labs"
        case (.stair, .vi): "Cầu thang"
        case (.stair, .en): "Stairs"
        case (.gate, .vi): "Cổng vào"
        case (.gate, .en): "Gates"
        case (.wc, _): "WC"
        }
    }

    private func symbolName(for category: MapCategory) -> String {
        switch category {
        case .department: "building.2"
        case .lab: "desktopcomputer"
        case .stair: "stairs"
        case .gate: "door.left.hand.open"
        case .wc: "figure.stand.line.dotted.figure.stand"
        }
    }

    private func badgeTone(for result: MapSearchResult) -> StatusPillTone {
        switch result.selection {
        case .room: .blue
        case .building: .copper
        case .stair: .warning
        case .gate: .success
        }
    }
}
