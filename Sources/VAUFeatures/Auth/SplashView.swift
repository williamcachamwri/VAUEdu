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
                VAUSchoolLogo(height: 60)

                Text(L10n.string("brand.school_name", language: language))
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                ProgressView()
                    .tint(palette.secondaryInk)
                    .padding(.top, VAUSpacing.xs)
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
