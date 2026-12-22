import SwiftUI

public struct SectionHeader: View {
    @Environment(\.vauPalette) private var palette
    private let title: String
    private let subtitle: String?
    private let actionTitle: String?
    private let showsChevron: Bool
    private let action: (() -> Void)?

    public init(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        showsChevron: Bool = true,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.showsChevron = showsChevron
        self.action = action
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .accessibilityAddTraits(.isHeader)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            }

            Spacer(minLength: VAUSpacing.xs)

            if let action {
                Button(action: action) {
                    HStack(spacing: VAUSpacing.xxs) {
                        if let actionTitle, !actionTitle.isEmpty {
                            Text(actionTitle)
                                .vauTextStyle(.footnoteMedium)
                        }
                        if showsChevron {
                            Image(systemName: "chevron.right")
                                .font(VAUType.footnoteMedium)
                                .imageScale(.small)
                        }
                    }
                    .foregroundStyle(palette.accentBlue)
                    .padding(.vertical, VAUSpacing.xxs)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.obsidianPressable)
            }
        }
    }
}
