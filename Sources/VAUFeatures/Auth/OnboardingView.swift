import SwiftUI
import VAUCore
import VAUDesignSystem

public struct OnboardingView: View {
    private struct Slide: Identifiable, Hashable {
        let id: Int
        let titleKey: String
        let bodyKey: String
        let systemImage: String?
    }

    private static let slides: [Slide] = [
        Slide(
            id: 0,
            titleKey: "auth.onboarding.page1_title",
            bodyKey: "auth.onboarding.page1_body",
            systemImage: nil
        ),
        Slide(
            id: 1,
            titleKey: "auth.onboarding.page2_title",
            bodyKey: "auth.onboarding.page2_body",
            systemImage: "map"
        ),
        Slide(
            id: 2,
            titleKey: "auth.onboarding.page3_title",
            bodyKey: "auth.onboarding.page3_body",
            systemImage: "books.vertical"
        ),
    ]

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentPage = 0

    private let language: AppLanguage
    private let onSelectLanguage: (AppLanguage) -> Void
    private let onComplete: () -> Void
    private let onEnterDemo: () -> Void

    public init(
        language: AppLanguage,
        onSelectLanguage: @escaping (AppLanguage) -> Void,
        onComplete: @escaping () -> Void,
        onEnterDemo: @escaping () -> Void
    ) {
        self.language = language
        self.onSelectLanguage = onSelectLanguage
        self.onComplete = onComplete
        self.onEnterDemo = onEnterDemo
    }

    public var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, VAUSpacing.screenHorizontal)
                    .padding(.top, VAUSpacing.sm)

                slideDeck
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                footerControls
                    .padding(.horizontal, VAUSpacing.screenHorizontal)
                    .padding(.bottom, VAUSpacing.lg)
            }
        }
        .vauSensoryFeedback(trigger: currentPage, style: .selection)
    }

    private var headerBar: some View {
        HStack(spacing: VAUSpacing.sm) {
            VAUSchoolLogo(height: 24)

            Spacer(minLength: VAUSpacing.xs)

            OnboardingLanguagePill(
                language: language,
                onSelect: onSelectLanguage
            )

            if currentPage < Self.slides.count - 1 {
                Button(action: onComplete) {
                    Text(L10n.string("auth.onboarding.skip", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .foregroundStyle(palette.secondaryInk)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, VAUSpacing.xxs)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
            }
        }
    }

    @ViewBuilder
    private var slideDeck: some View {
        #if os(iOS)
        TabView(selection: $currentPage) {
            ForEach(Self.slides) { slide in
                slidePage(slide)
                    .tag(slide.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        #else
        slidePage(Self.slides[currentPage])
            .id(currentPage)
            .transition(.opacity)
            .animation(
                VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion),
                value: currentPage
            )
        #endif
    }

    private func slidePage(_ slide: Slide) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xl) {
            Spacer(minLength: VAUSpacing.md)

            Group {
                if let symbol = slide.systemImage {
                    ZStack {
                        RoundedRectangle(cornerRadius: VAURadius.card + 4, style: .continuous)
                            .fill(palette.surface)
                        RoundedRectangle(cornerRadius: VAURadius.card + 4, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                        Image(systemName: symbol)
                            .font(.system(size: 36, weight: .regular))
                            .foregroundStyle(palette.primaryInk)
                    }
                    .frame(width: 84, height: 84)
                } else {
                    VAUSchoolLogo(height: 60)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Text(L10n.string(slide.titleKey, language: language))
                    .font(.system(.title, design: .default, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.string(slide.bodyKey, language: language))
                    .vauTextStyle(.body)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: VAUSpacing.md)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, VAUSpacing.screenHorizontal)
    }

    private var footerControls: some View {
        VStack(spacing: VAUSpacing.md) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(Self.slides) { slide in
                    let isSelected = slide.id == currentPage
                    Capsule()
                        .fill(isSelected ? palette.accentBlue : palette.hairline)
                        .frame(width: isSelected ? 22 : 6, height: 6)
                        .animation(
                            VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion),
                            value: currentPage
                        )
                        .onTapGesture {
                            currentPage = slide.id
                        }
                }
                Spacer()
            }

            let isLastSlide = currentPage == Self.slides.count - 1
            let buttonShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

            Button {
                if isLastSlide {
                    onComplete()
                } else {
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        currentPage += 1
                    }
                }
            } label: {
                Text(
                    L10n.string(
                        isLastSlide ? "auth.onboarding.login" : "auth.onboarding.continue",
                        language: language
                    )
                )
                .vauTextStyle(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(palette.accentBlue, in: buttonShape)
            }
            .buttonStyle(.obsidianPressable)

            Button(action: onEnterDemo) {
                Text(L10n.string("auth.login.demo_mode", language: language))
                    .vauTextStyle(.footnoteMedium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                    .foregroundStyle(palette.secondaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, VAUSpacing.xs)
            }
            .buttonStyle(.obsidianPressable)
        }
    }
}

private struct OnboardingLanguagePill: View {
    @Environment(\.vauPalette) private var palette
    let language: AppLanguage
    let onSelect: (AppLanguage) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppLanguage.allCases, id: \.self) { option in
                let isSelected = option == language
                Button {
                    onSelect(option)
                } label: {
                    Text(option.rawValue.uppercased())
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(isSelected ? palette.primaryInk : palette.secondaryInk)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? palette.elevatedSurface : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.surface, in: Capsule())
        .overlay {
            Capsule().strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}
