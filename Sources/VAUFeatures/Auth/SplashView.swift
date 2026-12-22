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
        GeometryReader { proxy in
            let runwayHeight = min(proxy.size.height * 0.32, 300)
            ZStack(alignment: .bottom) {
                palette.canvas.ignoresSafeArea()
                RunwayLights()
                    .frame(height: runwayHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: 16) {
                    VAASignature(complete: isRevealed || reduceMotion)
                        .frame(width: 62 * 1042 / 575, height: 62)
                        .accessibilityHidden(true)
                    Text(L10n.string("brand.school_name", language: language))
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .opacity(isRevealed || reduceMotion ? 1 : 0)
                        .offset(y: isRevealed || reduceMotion ? 0 : 5)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.36).delay(0.76), value: isRevealed)
                }
                .padding(.horizontal, 24)
                .position(x: proxy.size.width / 2, y: proxy.size.height * 0.42)
            }
        }
        .onAppear {
            isRevealed = true
        }
    }
}

/// The reveal follows the three strokes of the original 1042 × 575 lockup.
/// The SVG supplies the final contours and the outlined university lettering.
private struct VAASignature: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let complete: Bool

    var body: some View {
        VStack(spacing: 0) {
            (palette.isDark ? Color.white : Color(red: 22/255, green: 39/255, blue: 67/255))
                .frame(height: 62 * 460 / 575)
                .mask {
                    SignatureInk(fraction: complete ? 1 : 0)
                        .animation(reduceMotion ? nil : .linear(duration: 0.85), value: complete)
                }
            (palette.isDark ? Color.white : Color(red: 163/255, green: 115/255, blue: 48/255))
                .opacity(complete ? 1 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.24).delay(0.65), value: complete)
        }
        .mask {
            #if os(iOS)
            Image("VAALockup").resizable().scaledToFit()
            #else
            VAUSchoolLogo(height: 62)
            #endif
        }
    }
}

private nonisolated struct SignatureInk: Shape {
    var fraction: CGFloat
    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        if fraction >= 1 { return Path(rect) }
        var ink = Path()
        let strokes: [[CGPoint]] = [
            [.init(x: 60, y: -85), .init(x: 60, y: 447), .init(x: 491, y: -64)],
            [.init(x: 166, y: 497), .init(x: 591, y: -5), .init(x: 591, y: 478)],
            [.init(x: 656, y: 379), .init(x: 982, y: -5), .init(x: 982, y: 478)]
        ]
        for (index, points) in strokes.enumerated() {
            let t = min(1, max(0, (fraction - CGFloat(index) * 0.23) / 0.54))
            guard t > 0 else { continue }
            var line = Path()
            line.addLines(points)
            let visible = line.trimmedPath(from: 0, to: t * t * (3 - 2 * t))
            ink.addPath(visible.strokedPath(StrokeStyle(lineWidth: 126, lineJoin: .miter)))
        }
        return ink.applying(.init(scaleX: rect.width / 1042, y: rect.height / 460))
    }
}

private struct RunwayLights: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || phase != .active)) { tick in
            let movement = reduceMotion ? 0 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.58) / 0.58
            Canvas { context, size in
                let center = size.width / 2
                for index in 0..<12 {
                    let t = (Double(index) + movement) / 12
                    let depth = t * t
                    let y = size.height * depth
                    let spread = 7 + depth * size.width * 0.41
                    let radius = 0.9 + 2.6 * depth
                    let alpha = min(1, (1 - t) * 6) * t
                    for x in [center - spread, center + spread] {
                        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)),
                                     with: .color(palette.accentBlue.opacity(alpha)))
                    }
                    context.fill(Path(roundedRect: CGRect(x: center - radius * 0.6, y: y, width: radius * 1.2,
                                                          height: t * size.height * 0.07), cornerRadius: 1),
                                 with: .color(palette.primaryInk.opacity(alpha * 0.46)))
                }
            }
        }
    }
}
