import SwiftUI
import VAUCore
import VAUDesignSystem

public struct SplashView: View {
    static let duration: TimeInterval = 1.55
    static let departure = AnyTransition.asymmetric(
        insertion: .identity,
        removal: .modifier(active: DepartureMask(progress: 1), identity: DepartureMask(progress: 0))
            .animation(.timingCurve(0.38, 0, 0.22, 1, duration: VAUAnimation.smoothDuration))
    )

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launched = false
    private let language: AppLanguage

    public init(language: AppLanguage = .vi) {
        self.language = language
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = min(182, proxy.size.width * 0.38, proxy.size.height * 0.36)
            let visible = launched || reduceMotion
            VStack(spacing: VAUSpacing.xl) {
                Color.clear
                    .frame(width: width, height: width * 439 / 1042)
                    .overlay {
                        VAALaunchArtwork(markWidth: width, elapsed: visible ? Self.duration : 0)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .animation(reduceMotion ? nil : .linear(duration: Self.duration), value: launched)
                    }
                Text(L10n.string("brand.school_name", language: language))
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, VAUSpacing.xl)
                    .opacity(visible ? 1 : 0)
                    .offset(y: visible ? 0 : VAUAnimation.entranceOffsetY)
                    .animation(reduceMotion ? nil : VAUAnimation.smooth.delay(0.92), value: launched)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(palette.canvas.ignoresSafeArea())
        .onAppear { launched = true }
    }
}

/// Reveal the destination along the flight direction, from lower left to upper right.
private struct DepartureMask: ViewModifier, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let feather: CGFloat = 0.24
        let leading = progress * (1 + feather)
        let trailing = leading - feather
        content.mask {
            LinearGradient(
                colors: [.clear, .white],
                startPoint: UnitPoint(x: trailing, y: 1 - trailing),
                endPoint: UnitPoint(x: leading, y: 1 - leading)
            )
            .ignoresSafeArea()
        }
    }
}
