import SwiftUI

nonisolated public enum StatusPillTone: String, CaseIterable, Hashable, Sendable {
    case neutral
    case blue
    case copper
    case success
    case warning
    case danger

    public func foregroundSpec(in specs: VAUColorSpecs) -> VAUSRGB {
        switch self {
        case .neutral: specs.secondaryInk
        case .blue: specs.accentBlue
        case .copper: specs.accentCopper
        case .success: specs.success
        case .warning: specs.warning
        case .danger: specs.danger
        }
    }

    public func backgroundSpec(in specs: VAUColorSpecs) -> VAUSRGB {
        switch self {
        case .neutral: specs.elevatedSurface
        case .blue: specs.subtleBlueFill
        case .copper: specs.subtleCopperFill
        case .success: specs.subtleSuccessFill
        case .warning: specs.subtleWarningFill
        case .danger: specs.subtleDangerFill
        }
    }

    public func foreground(in palette: VAUColorTokens) -> Color {
        foregroundSpec(in: palette.specs).color
    }

    public func background(in palette: VAUColorTokens) -> Color {
        backgroundSpec(in: palette.specs).color
    }

    public func border(in palette: VAUColorTokens) -> Color {
        switch self {
        case .neutral:
            palette.hairline
        case .blue, .copper, .success, .warning, .danger:
            foreground(in: palette).opacity(palette.isDark ? 0.24 : 0.20)
        }
    }
}

public struct StatusPill: View {
    @Environment(\.vauPalette) private var palette
    private let title: String
    private let tone: StatusPillTone
    private let systemImage: String?
    private let compact: Bool
    private let flexible: Bool

    public init(
        _ title: String,
        tone: StatusPillTone = .neutral,
        systemImage: String? = nil,
        compact: Bool = false,
        flexible: Bool = false
    ) {
        self.title = title
        self.tone = tone
        self.systemImage = systemImage
        self.compact = compact
        self.flexible = flexible
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 5 : 7, style: .continuous)
        let base = HStack(spacing: VAUSpacing.xxs) {
            if let systemImage, !systemImage.isEmpty {
                Image(systemName: systemImage)
                    .font(VAUType.footnoteMedium)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }

            Text(title)
                .vauTextStyle(.footnoteMedium)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(flexible ? 1.0 : 0.85)
                .allowsTightening(true)
        }
        .foregroundStyle(tone.foreground(in: palette))
        .padding(.horizontal, compact ? VAUSpacing.xs : VAUSpacing.sm)
        .padding(.vertical, compact ? VAUSpacing.xxs : 6)
        .background(tone.background(in: palette), in: shape)
        .overlay {
            shape.strokeBorder(tone.border(in: palette), lineWidth: VAURadius.hairline)
        }

        if flexible {
            base
        } else {
            base.fixedSize(horizontal: true, vertical: false)
        }
    }
}
