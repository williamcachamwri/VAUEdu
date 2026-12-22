import SwiftUI

// Liquid Glass is reserved exclusively for floating chrome (HUD pills,
// floating bars, modal controls) and must never wrap scrolling feed cards.
public struct VAUFloatingGlassModifier<S: Shape>: ViewModifier {
    private let shape: S
    private let interactive: Bool
    private let tint: Color?

    public init(
        in shape: S,
        interactive: Bool = false,
        tint: Color? = nil
    ) {
        self.shape = shape
        self.interactive = interactive
        self.tint = tint
    }

    public func body(content: Content) -> some View {
        var glass: Glass = .regular
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive()
        }
        return content.glassEffect(glass, in: shape)
    }
}

extension View {
    public func vauFloatingGlass<S: Shape>(
        in shape: S = Capsule(),
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            VAUFloatingGlassModifier(
                in: shape,
                interactive: interactive,
                tint: tint
            )
        )
    }
}

public struct VAUFloatingGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(
        spacing: CGFloat = VAUSpacing.sm,
        @ViewBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        GlassEffectContainer(spacing: spacing) {
            content
        }
    }
}

public struct VAUFloatingGlassBar<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(
        spacing: CGFloat = VAUSpacing.xs,
        @ViewBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) {
                content
            }
        }
    }
}
