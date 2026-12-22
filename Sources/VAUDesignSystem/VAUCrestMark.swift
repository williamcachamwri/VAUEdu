import SwiftUI

nonisolated public struct VAUCrestMark: Shape, Sendable {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        let side = min(rect.width, rect.height)
        guard side > 0 else { return path }

        let originX = rect.midX - side * 0.5
        let originY = rect.midY - side * 0.5

        func point(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
            CGPoint(x: originX + nx * side, y: originY + ny * side)
        }

        // Left swept aerospace delta wing (left half of V monogram).
        path.move(to: point(0.06, 0.24))
        path.addLine(to: point(0.24, 0.31))
        path.addLine(to: point(0.45, 0.66))
        path.addLine(to: point(0.45, 0.88))
        path.closeSubpath()

        // Right swept aerospace delta wing (mirrored across x = 0.5).
        path.move(to: point(0.94, 0.24))
        path.addLine(to: point(0.76, 0.31))
        path.addLine(to: point(0.55, 0.66))
        path.addLine(to: point(0.55, 0.88))
        path.closeSubpath()

        // Central rising delta fuselage spire (forms the inner A apex).
        path.move(to: point(0.50, 0.10))
        path.addLine(to: point(0.64, 0.42))
        path.addLine(to: point(0.54, 0.36))
        path.addLine(to: point(0.50, 0.54))
        path.addLine(to: point(0.46, 0.36))
        path.addLine(to: point(0.36, 0.42))
        path.closeSubpath()

        return path
    }
}

public struct VAUBrandLockup: View {
    public enum Presentation: Equatable, Hashable, Sendable {
        case compact
        case hero
    }

    @Environment(\.vauPalette) private var palette
    private let title: String
    private let subtitle: String?
    private let presentation: Presentation
    private let tint: Color?

    public init(
        title: String = "VAU",
        subtitle: String? = nil,
        presentation: Presentation = .compact,
        tint: Color? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.presentation = presentation
        self.tint = tint
    }

    public var body: some View {
        let markColor = tint ?? palette.accentCopper

        switch presentation {
        case .compact:
            HStack(spacing: VAUSpacing.xs) {
                VAUCrestMark()
                    .fill(markColor)
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
            }
        case .hero:
            VStack(spacing: VAUSpacing.sm) {
                let badgeShape = RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
                ZStack {
                    badgeShape
                        .fill(palette.elevatedSurface)
                    badgeShape
                        .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    VAUCrestMark()
                        .fill(markColor)
                        .padding(14)
                }
                .frame(width: 68, height: 68)
                .accessibilityHidden(true)

                VStack(spacing: VAUSpacing.xxs) {
                    Text(title)
                        .vauTextStyle(.display)
                        .foregroundStyle(palette.primaryInk)

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.center)
                    }
                }
            }
        }
    }
}
