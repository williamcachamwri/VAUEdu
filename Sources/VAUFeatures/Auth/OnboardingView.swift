import SwiftUI
import VAUCore
import VAUDesignSystem

public struct OnboardingView: View {
    private struct Slide: Identifiable, Hashable {
        let id: Int
        let titleKey: String
        let bodyKey: String
        let tag: String
    }

    private static let slides: [Slide] = [
        Slide(
            id: 0,
            titleKey: "auth.onboarding.page1_title",
            bodyKey: "auth.onboarding.page1_body",
            tag: "01"
        ),
        Slide(
            id: 1,
            titleKey: "auth.onboarding.page2_title",
            bodyKey: "auth.onboarding.page2_body",
            tag: "02"
        ),
        Slide(
            id: 2,
            titleKey: "auth.onboarding.page3_title",
            bodyKey: "auth.onboarding.page3_body",
            tag: "03"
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
            VAUBrandLockup(
                title: L10n.string("brand.short_name", language: language),
                presentation: .compact
            )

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
                        .minimumScaleFactor(0.82)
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

            OnboardingGeometryCanvas(slideIndex: slide.id)
                .frame(maxWidth: .infinity)
                .frame(height: 248)

            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    Text("\(slide.tag) / 03")
                        .font(VAUType.code)
                        .tracking(1.0)
                        .foregroundStyle(palette.accentCopper)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Rectangle()
                        .fill(palette.hairline)
                        .frame(width: 28, height: 1)
                        .accessibilityHidden(true)

                    Text("VAU · OBSIDIAN")
                        .font(VAUType.code)
                        .tracking(1.0)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                }

                Text(L10n.string(slide.titleKey, language: language))
                    .font(.system(.title, design: .default, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.string(slide.bodyKey, language: language))
                    .vauTextStyle(.body)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: VAUSpacing.md)
        }
        .padding(.horizontal, VAUSpacing.screenHorizontal)
    }

    private var footerControls: some View {
        VStack(spacing: VAUSpacing.md) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(Self.slides) { slide in
                    let isSelected = slide.id == currentPage
                    Capsule()
                        .fill(isSelected ? palette.accentBlue : palette.hairline)
                        .frame(width: isSelected ? 24 : 8, height: 6)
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
                    .minimumScaleFactor(0.82)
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
                        .vauTextStyle(.code)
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

private struct OnboardingGeometryCanvas: View {
    @Environment(\.vauPalette) private var palette
    let slideIndex: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.card + 4, style: .continuous)
        ZStack {
            shape.fill(palette.surface)

            Canvas { context, size in
                drawPrecisionGrid(in: &context, size: size)
                switch slideIndex {
                case 0:
                    drawAviationCompass(in: &context, size: size)
                case 1:
                    drawCampusElevation(in: &context, size: size)
                default:
                    drawStudyTelemetry(in: &context, size: size)
                }
            }
            .clipShape(shape)

            centerOverlay
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.accentCopper.opacity(palette.isDark ? 0.78 : 0.62))
                .frame(height: 1.5)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var centerOverlay: some View {
        switch slideIndex {
        case 0:
            VAUCrestMark()
                .fill(palette.accentCopper)
                .frame(width: 64, height: 64)
        case 1:
            VStack(spacing: VAUSpacing.xs) {
                Image(systemName: "cube.transparent")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(palette.accentBlue)
                Text("CS1 / CS2 / F100")
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.secondaryInk)
            }
        default:
            VStack(spacing: VAUSpacing.xs) {
                Image(systemName: "books.vertical")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(palette.accentCopper)
                Text("PDF / GPA / 30m")
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private func drawPrecisionGrid(in context: inout GraphicsContext, size: CGSize) {
        let step: CGFloat = 28
        var path = Path()
        var x: CGFloat = step
        while x < size.width {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
            x += step
        }
        var y: CGFloat = step
        while y < size.height {
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            y += step
        }
        context.stroke(path, with: .color(palette.hairline.opacity(0.65)), lineWidth: 0.5)
    }

    private func drawAviationCompass(in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let radii: [CGFloat] = [56, 86, 114]
        for (index, radius) in radii.enumerated() {
            let circle = Path(
                ellipseIn: CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
            let color = index == 1 ? palette.accentCopper.opacity(0.35) : palette.hairline
            context.stroke(circle, with: .color(color), lineWidth: index == 1 ? 1.0 : 0.75)
        }

        var horizon = Path()
        horizon.move(to: CGPoint(x: 24, y: center.y))
        horizon.addLine(to: CGPoint(x: size.width - 24, y: center.y))
        context.stroke(horizon, with: .color(palette.accentBlue.opacity(0.35)), lineWidth: 1.0)

        var degreeTicks = Path()
        for step in 0..<24 {
            let angle = Double(step) * (.pi * 2.0 / 24.0)
            let inner: CGFloat = step % 6 == 0 ? 79 : 82
            let outer: CGFloat = 86
            degreeTicks.move(
                to: CGPoint(
                    x: center.x + CGFloat(cos(angle)) * inner,
                    y: center.y + CGFloat(sin(angle)) * inner
                )
            )
            degreeTicks.addLine(
                to: CGPoint(
                    x: center.x + CGFloat(cos(angle)) * outer,
                    y: center.y + CGFloat(sin(angle)) * outer
                )
            )
        }
        context.stroke(degreeTicks, with: .color(palette.accentCopper.opacity(0.45)), lineWidth: 0.9)

        var runwayTicks = Path()
        var rx: CGFloat = 32
        while rx <= size.width - 32 {
            let major = Int(rx) % 32 == 0
            runwayTicks.move(to: CGPoint(x: rx, y: size.height - 16))
            runwayTicks.addLine(to: CGPoint(x: rx, y: size.height - (major ? 24 : 20)))
            rx += 16
        }
        context.stroke(runwayTicks, with: .color(palette.hairline), lineWidth: 0.8)
    }

    private func drawCampusElevation(in context: inout GraphicsContext, size: CGSize) {
        let midX = size.width * 0.5
        let baseY = size.height * 0.74
        for level in 0..<3 {
            let dy = CGFloat(level) * 28
            let halfW: CGFloat = 108 - CGFloat(level) * 10
            var plane = Path()
            plane.move(to: CGPoint(x: midX, y: baseY - 38 - dy))
            plane.addLine(to: CGPoint(x: midX + halfW, y: baseY - dy))
            plane.addLine(to: CGPoint(x: midX, y: baseY + 26 - dy))
            plane.addLine(to: CGPoint(x: midX - halfW, y: baseY - dy))
            plane.closeSubpath()
            let stroke = level == 2 ? palette.accentBlue.opacity(0.55) : palette.hairline
            context.stroke(plane, with: .color(stroke), lineWidth: level == 2 ? 1.2 : 0.8)
        }

        var route = Path()
        route.move(to: CGPoint(x: midX - 76, y: baseY + 18))
        route.addLine(to: CGPoint(x: midX - 18, y: baseY - 6))
        route.addLine(to: CGPoint(x: midX + 34, y: baseY - 26))
        route.addLine(to: CGPoint(x: midX + 68, y: baseY - 58))
        context.stroke(
            route,
            with: .color(palette.accentCopper.opacity(0.8)),
            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 5])
        )
    }

    private func drawStudyTelemetry(in context: inout GraphicsContext, size: CGSize) {
        var curve = Path()
        let startX: CGFloat = 32
        let endX = size.width - 32
        let baseY = size.height * 0.76
        curve.move(to: CGPoint(x: startX, y: baseY))
        curve.addCurve(
            to: CGPoint(x: endX, y: size.height * 0.28),
            control1: CGPoint(x: size.width * 0.36, y: baseY - 12),
            control2: CGPoint(x: size.width * 0.62, y: size.height * 0.32)
        )
        context.stroke(curve, with: .color(palette.accentBlue.opacity(0.55)), lineWidth: 1.5)

        let bars: [CGFloat] = [0.28, 0.45, 0.62, 0.78]
        for (idx, fraction) in bars.enumerated() {
            let x = startX + (endX - startX) * CGFloat(idx + 1) / 5.0
            let barHeight = size.height * 0.36 * fraction
            let rect = CGRect(x: x - 6, y: baseY - barHeight, width: 12, height: barHeight)
            let fill = idx == 3 ? palette.accentCopper.opacity(0.30) : palette.elevatedSurface
            context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(fill))
        }
    }
}
