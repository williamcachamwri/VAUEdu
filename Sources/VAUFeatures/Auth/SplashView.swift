import SwiftUI
import VAUCore
import VAUDesignSystem

public struct SplashView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false

    private let language: AppLanguage

    public init(language: AppLanguage = .vi) {
        self.language = language
    }

    public var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            VStack(spacing: VAUSpacing.lg) {
                ZStack {
                    Canvas { context, size in
                        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        for (index, radius) in [38.0, 52.0].enumerated() {
                            let rect = CGRect(
                                x: center.x - radius,
                                y: center.y - radius,
                                width: radius * 2,
                                height: radius * 2
                            )
                            let color = index == 0
                                ? palette.accentCopper.opacity(0.35)
                                : palette.hairline
                            context.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 0.75)
                        }
                    }
                    .frame(width: 112, height: 112)

                    VAUCrestMark()
                        .fill(palette.accentCopper)
                        .frame(width: 48, height: 48)
                }
                .accessibilityHidden(true)

                VStack(spacing: VAUSpacing.xxs) {
                    Text(L10n.string("brand.short_name", language: language))
                        .font(.system(.title, design: .default, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)

                    Text(L10n.string("brand.school_name", language: language))
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ProgressView()
                    .tint(palette.secondaryInk)
                    .padding(.top, VAUSpacing.sm)
            }
            .padding(.horizontal, VAUSpacing.xl)
            .opacity(VAUAnimation.entranceOpacity(visible: isRevealed))
            .scaleEffect(VAUAnimation.entranceScale(visible: isRevealed, reduceMotion: reduceMotion))
            .animation(
                VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion),
                value: isRevealed
            )
        }
        .onAppear {
            isRevealed = true
        }
    }
}
