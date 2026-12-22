import SwiftUI
import VAUCore
import VAUDesignSystem

public struct OnboardingView: View {
    private struct Slide: Identifiable, Hashable {
        let id: Int
        let titleKey: String
        let bodyKey: String
        let route: FlightChart.Route
    }

    private static let slides: [Slide] = [
        Slide(
            id: 0,
            titleKey: "auth.onboarding.page1_title",
            bodyKey: "auth.onboarding.page1_body",
            route: .manila
        ),
        Slide(
            id: 1,
            titleKey: "auth.onboarding.page2_title",
            bodyKey: "auth.onboarding.page2_body",
            route: .hanoi
        ),
        Slide(
            id: 2,
            titleKey: "auth.onboarding.page3_title",
            bodyKey: "auth.onboarding.page3_body",
            route: .hongKong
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
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    headerBar
                        .padding(.horizontal, 22)
                        .padding(.top, 12)

                    let slide = Self.slides[currentPage]
                    ChartHorizon(route: slide.route)
                        .frame(height: max(220, min(540, proxy.size.height * 0.52)))
                        .padding(16)
                        .id(slide.id)
                        .transition(.opacity)
                        .animation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion), value: slide.id)
                    Spacer(minLength: 4)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            Text("0\(currentPage + 1) / 03")
                                .font(VAUType.code)
                                .foregroundStyle(palette.accentCopper)
                                .contentTransition(reduceMotion ? .opacity : .numericText())
                            RunwayScale().foregroundStyle(palette.tertiaryInk.opacity(0.45))
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.string(slide.titleKey, language: language))
                                .vauTextStyle(.displayLarge)
                                .foregroundStyle(palette.primaryInk)
                                .accessibilityAddTraits(.isHeader)
                            Text(L10n.string(slide.bodyKey, language: language))
                                .vauTextStyle(.body)
                                .lineSpacing(3)
                                .foregroundStyle(palette.secondaryInk)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(currentPage)
                        .transition(reduceMotion ? .opacity : .offset(y: 10).combined(with: .opacity))
                        footerControls.padding(.top, 14)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .frame(maxWidth: 540)
                }
                .frame(minHeight: proxy.size.height)
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                    let delta = drag.translation
                    guard abs(delta.width) > max(40, abs(delta.height)) else { return }
                    select(currentPage + (delta.width < 0 ? 1 : -1))
                })
                .accessibilityAdjustableAction { direction in
                    select(currentPage + (direction == .increment ? 1 : -1))
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(palette.canvas.ignoresSafeArea())
        .vauSensoryFeedback(trigger: currentPage, style: .selection)
    }

    private func select(_ page: Int) {
        guard Self.slides.indices.contains(page) else { return }
        withAnimation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)) {
            currentPage = page
        }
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

    private var footerControls: some View {
        VStack(spacing: 8) {
            let isLastSlide = currentPage == Self.slides.count - 1
            let buttonShape = Capsule()

            Button {
                if isLastSlide {
                    onComplete()
                } else {
                    select(currentPage + 1)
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
                .foregroundStyle(palette.canvas)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(palette.primaryInk, in: buttonShape)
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

struct OnboardingLanguagePill: View {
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
