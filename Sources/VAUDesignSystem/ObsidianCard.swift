import SwiftUI

public struct ObsidianCard<Content: View>: View {
    @Environment(\.vauPalette) private var palette
    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let elevated: Bool
    private let borderColor: Color?
    private let content: Content

    public init(
        padding: CGFloat = VAUSpacing.cardPadding,
        cornerRadius: CGFloat = VAURadius.card,
        elevated: Bool = false,
        borderColor: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.elevated = elevated
        self.borderColor = borderColor
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(elevated ? palette.elevatedSurface : palette.surface, in: shape)
            .clipShape(shape)
            .overlay {
                if let borderColor {
                    shape.strokeBorder(borderColor, lineWidth: 1)
                } else if elevated {
                    shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                }
            }
    }
}

public struct ObsidianPressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public let pressedScale: CGFloat

    public init(pressedScale: CGFloat = VAUAnimation.pressScale) {
        self.pressedScale = pressedScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = if reduceMotion || !configuration.isPressed {
            1.0
        } else {
            pressedScale
        }
        let opacity: Double = if !configuration.isPressed {
            1.0
        } else if reduceMotion {
            0.82
        } else {
            0.92
        }

        configuration.label
            .scaleEffect(scale)
            .opacity(opacity)
            .animation(
                VAUAnimation.reduced(VAUAnimation.press, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

extension ButtonStyle where Self == ObsidianPressableButtonStyle {
    public static var obsidianPressable: ObsidianPressableButtonStyle {
        ObsidianPressableButtonStyle()
    }

    public static func obsidianPressable(scale: CGFloat) -> ObsidianPressableButtonStyle {
        ObsidianPressableButtonStyle(pressedScale: scale)
    }
}

public struct ObsidianDivider: View {
    @Environment(\.vauPalette) private var palette
    private let axis: Axis
    private let inset: CGFloat

    public init(axis: Axis = .horizontal, inset: CGFloat = 0) {
        self.axis = axis
        self.inset = inset
    }

    public var body: some View {
        switch axis {
        case .horizontal:
            palette.hairline
                .frame(maxWidth: .infinity)
                .frame(height: VAURadius.hairline)
                .padding(.leading, inset)
                .accessibilityHidden(true)
        case .vertical:
            palette.hairline
                .frame(width: VAURadius.hairline)
                .frame(maxHeight: .infinity)
                .padding(.top, inset)
                .accessibilityHidden(true)
        }
    }
}
