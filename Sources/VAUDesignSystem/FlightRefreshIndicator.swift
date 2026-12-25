import SwiftUI

/// A side elevation drawn in a 280 × 64 point artboard. Only the sky and
/// aircraft need a clock, and only for the duration of a refresh.
struct FlightRefreshIndicator: View {
    @Environment(\.vauPalette) private var palette
    let pull: FlightRefreshState
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(paused: pull.startedAt == nil || reduceMotion)) { clock in
            let flight = FlightFrame(pull: pull, now: clock.date, reduceMotion: reduceMotion)
            Canvas { context, size in
                let scale = min(1, size.width / 280)
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: -140, y: -32)
                sky(&context, flight)
                runway(&context, flight)
                aircraft(&context, flight)
            }
            .opacity(min(1, pull.progress * 2.4) * (1 - flight.exit))
        }
        .frame(maxWidth: 280)
        .mask {
            LinearGradient(colors: [.clear, .black, .black, .black, .black, .black, .clear],
                           startPoint: .leading, endPoint: .trailing)
        }
    }

    private func sky(_ context: inout GraphicsContext, _ flight: FlightFrame) {
        let sun = CGRect(x: 195 - flight.parallax * 0.08, y: 24 - 12 * flight.rise, width: 15, height: 15)
        context.fill(Path(ellipseIn: sun), with: .color(palette.accentCopper.opacity(0.85)))
        // Two layers of clouds pass at different speeds. Wrap beyond the edge mask.
        for i in 0..<6 {
            let near = i.isMultiple(of: 2)
            let drift = (near ? 1.0 : 0.44) * flight.parallax
            let x = (CGFloat(i) * 64 + 52 - drift).truncatingRemainder(dividingBy: 384)
            var layer = context
            layer.translateBy(x: (x < 0 ? x + 384 : x) - 50,
                              y: (near ? 36 : 16) + CGFloat(i % 3) * 3 + flight.rise * 10)
            let scale: CGFloat = near ? 1 : 0.65
            layer.scaleBy(x: scale, y: scale)
            let cloud = Path { path in
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: 10, y: -5), control1: CGPoint(x: 1, y: -5), control2: CGPoint(x: 6, y: -7))
                path.addCurve(to: CGPoint(x: 30, y: -7), control1: CGPoint(x: 12, y: -17), control2: CGPoint(x: 27, y: -18))
                path.addCurve(to: CGPoint(x: 40, y: 0), control1: CGPoint(x: 36, y: -8), control2: CGPoint(x: 40, y: -4))
                path.closeSubpath()
            }
            layer.fill(cloud, with: .color(palette.accentBlue.opacity(near ? 0.13 : 0.08)))
            layer.stroke(cloud, with: .color(palette.accentBlue.opacity(0.32)), lineWidth: 0.8)
        }
    }

    private func runway(_ context: inout GraphicsContext, _ flight: FlightFrame) {
        let y = 51 + flight.rise * 8
        context.opacity *= 1 - flight.rise * 0.8
        let centerline = Path { path in
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: 280, y: y))
        }
        context.stroke(centerline, with: .color(palette.tertiaryInk.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 1, dash: [9, 5], dashPhase: flight.parallax * 2))
        for i in 0...16 {
            let x = CGFloat(i) * 14 + 28
            let lit = pull.armed || pull.startedAt != nil || x < flight.x
            let color = lit ? palette.accentBlue : palette.tertiaryInk.opacity(0.42)
            let radius = lit ? 1.6 : 1.0
            let light = CGRect(x: x - radius, y: y + 5 - radius, width: 2 * radius, height: 2 * radius)
            context.fill(Path(ellipseIn: light), with: .color(color))
        }
        context.opacity = 1
    }

    private func aircraft(_ context: inout GraphicsContext, _ flight: FlightFrame) {
        context.translateBy(x: flight.x, y: flight.y)
        context.rotate(by: .degrees(flight.pitch))
        let color = pull.armed || pull.startedAt != nil ? palette.accentBlue : palette.primaryInk
        for i in 0...1 {
            let length = (30 + flight.rise * 50 + flight.exit * 90) * (i == 0 ? 1 : 0.72)
            let start = CGPoint(x: -19, y: i == 0 ? 1 : 5)
            let end = CGPoint(x: -19 - length, y: start.y)
            let trail = Path { path in
                path.move(to: start)
                path.addLine(to: end)
            }
            context.stroke(trail, with: .linearGradient(Gradient(colors: [color.opacity(0.7), .clear]),
                                                       startPoint: start, endPoint: end), lineWidth: 1.4)
        }
        var jet = context.resolve(Image("RefreshJet", bundle: .module))
        jet.shading = .color(color)
        context.draw(jet, in: CGRect(x: -24, y: -11.2, width: 48, height: 22.4))
    }
}

private struct FlightFrame {
    let x, y, pitch, parallax, rise, exit: CGFloat

    init(pull: FlightRefreshState, now: Date, reduceMotion: Bool) {
        let progress = pull.progress
        let elapsed = pull.startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        let departure = pull.departedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        let lift = min(1, elapsed / VAUAnimation.smoothDuration)
        let leaving = min(1, departure / VAUAnimation.snappyDuration)
        exit = reduceMotion ? 0 : leaving * leaving
        rise = reduceMotion ? 0 : lift * lift * (3 - 2 * lift)
        let taxi = reduceMotion ? 1 : progress
        let rotation = reduceMotion ? 0 : max(0, (taxi - 0.7) / 0.3)
        let wave = sin(elapsed * 3.6) * rise
        x = 42 + 84 * taxi + 14 * rise + 134 * exit
        y = 38 - 5 * rotation - 7 * rise - 2 * wave - 23 * exit
        pitch = -14 * rotation + 12 * rise - 2 * wave - 16 * exit
        parallax = reduceMotion ? 0 : 48 * taxi + 62 * elapsed
    }
}
