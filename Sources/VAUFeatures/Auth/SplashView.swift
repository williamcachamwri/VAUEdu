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
                let badgeShape = RoundedRectangle(cornerRadius: VAURadius.card + 4, style: .continuous)
                ZStack {
                    badgeShape
                        .fill(palette.surface)
                    badgeShape
                        .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    VAUCrestMark()
                        .fill(palette.accentCopper)
                        .padding(18)
                }
                .frame(width: 84, height: 84)
                .accessibilityHidden(true)

                VStack(spacing: VAUSpacing.xxs) {
                    Text(L10n.string("brand.short_name", language: language))
                        .vauTextStyle(.display)
                        .foregroundStyle(palette.primaryInk)

                    Text(L10n.string("brand.school_name", language: language))
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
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
