import SwiftUI

struct FlightRefreshIndicator: View {
    @Environment(\.vauPalette) private var palette
    let pull: FlightRefreshState
    let reduceMotion: Bool

    var body: some View {
        let paused = reduceMotion || (pull.startedAt == nil && pull.circuitBeganAt == nil)
        TimelineView(.animation(paused: paused)) { clock in
            Canvas { context, size in
                let elapsed = seconds(since: pull.startedAt, at: clock.date)
                let exit = min(1, seconds(since: pull.departedAt, at: clock.date) / VAUAnimation.snappyDuration)
                let tension = reduceMotion ? 1 : pull.progress
                context.translateBy(x: size.width / 2, y: size.height / 2 + 12)

                // The aircraft leads the slanted reveal across the mark, then
                // departs along the outer stroke of the last A.
                let width: CGFloat = 48
                let height = width * 439 / 1042
                let mark = CGRect(x: -width / 2, y: -height, width: width, height: height)
                let travel = tension * tension * (3 - 2 * tension)
                let tip = CGPoint(x: mark.minX + width * travel, y: -height * travel)
                let lift = 1 - exp(-elapsed * 8)
                let route = RefreshFlightPath(size: size, tip: tip, progress: travel, pull: pull, reduceMotion: reduceMotion)
                let flight = route.pose(at: elapsed, exit: exit)
                let depth = min(1, route.depth)
                let phase = seconds(since: pull.circuitBeganAt, at: clock.date)
                    .truncatingRemainder(dividingBy: 1.6) / 1.6

                context.opacity = (1 - exit) * min(1, pull.progress * 3)
                var horizon = context
                horizon.opacity *= 1 - depth * 0.8 * (1 - lift)
                drawWave(in: horizon, span: min(106, size.width * 0.32), tip: tip, elapsed: elapsed)
                if route.depth > 0 && elapsed < route.duration {
                    drawCircuit(in: context, route: route, phase: phase, elapsed: elapsed)
                }
                var logo = context
                let recoil = sin(elapsed * 23) * exp(-elapsed * 7)
                let scale = 1 + depth * (0.22 * (1 - lift) - 0.16 * recoil)
                logo.translateBy(x: 0, y: mark.midY * (1 - scale))
                logo.scaleBy(x: scale, y: scale)
                drawMark(in: logo, rect: mark, progress: travel, lift: lift, elapsed: elapsed,
                         reflection: phase, depth: depth)
                if elapsed > 0 {
                    drawWake(in: context, route: route, elapsed: elapsed, exit: exit)
                }
                context.translateBy(x: flight.x, y: flight.y)
                context.rotate(by: .radians(flight.angle))
                var jet = context.resolve(Image("RefreshJet", bundle: .module))
                jet.shading = .color(palette.primaryInk)
                context.draw(jet, in: flight.imageRect)
            }
        }
    }

    private func seconds(since date: Date?, at now: Date) -> Double {
        guard !reduceMotion, let date else { return 0 }
        return max(0, now.timeIntervalSince(date))
    }

    private func drawMark(in context: GraphicsContext, rect: CGRect, progress: CGFloat, lift: CGFloat,
                          elapsed: Double, reflection: CGFloat, depth: CGFloat) {
        var ink = context
        // Match the forward slope of the three original strokes. Extend the mask
        // past both corners so neither end of the official mark gets cropped.
        let slant = rect.height * 0.84
        let edge = rect.minX - slant + progress * (rect.width + slant)
        let reveal = Path { path in
            path.move(to: CGPoint(x: rect.minX - slant, y: rect.minY))
            path.addLine(to: CGPoint(x: edge + slant, y: rect.minY))
            path.addLine(to: CGPoint(x: edge, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX - slant, y: rect.maxY))
            path.closeSubpath()
        }
        ink.clip(to: reveal)
        var letters = context.resolve(Image("RefreshVAAMark", bundle: .module))
        letters.shading = .linearGradient(Gradient(colors: [palette.primaryInk, palette.accentBlue]),
                                          startPoint: CGPoint(x: edge - 13, y: rect.midY),
                                          endPoint: CGPoint(x: edge + 3, y: rect.midY))
        ink.opacity *= 1 - 0.24 * lift
        ink.draw(letters, in: rect)

        // A single reflection reaches the final A just as the jet banks away.
        let sweep = elapsed > 0 ? elapsed / 0.26 : reflection * 1.45
        if elapsed == 0 { ink.opacity *= depth * 0.8 }
        if sweep > 0 && sweep < 1 {
            let x = rect.minX - slant + sweep * (rect.width + 2 * slant)
            let sheen = Gradient(colors: [.clear, palette.accentBlue, palette.primaryInk, .clear])
            letters.shading = .linearGradient(sheen, startPoint: CGPoint(x: x - 6, y: rect.midY - 5),
                                              endPoint: CGPoint(x: x + 6, y: rect.midY + 5))
            ink.draw(letters, in: rect)
        }
    }

    /// Each wing draws a tapered arc from the same point of the monogram.
    /// The light follows the distance along the curves, even with a held finger.
    private func drawCircuit(in context: GraphicsContext, route: RefreshFlightPath,
                             phase: CGFloat, elapsed: Double) {
        let end = route.distance(at: elapsed)
        let release = min(1, elapsed / route.duration)
        let fade = min(1, route.depth * 9) * (1 - release * release)
        let steps = max(6, Int(90 * end))
        var outer = Path()
        var inner = Path()
        outer.move(to: route.tip)
        inner.move(to: route.tip)
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let pose = route.circuit(at: end * t)
            let spread = t * t * (3 - 2 * t)
            let left = pose.wingtip(-spread)
            let right = pose.wingtip(spread)
            outer.addLine(to: left)
            inner.addLine(to: right)
        }

        // The two pulses chase the aircraft at slightly different speeds.
        // On release the point of origin travels forward, reeling in the arc.
        let start = release * release
        for (rail, tint, offset) in [(outer, palette.accentBlue, 0.0), (inner, palette.primaryInk, 0.08)] {
            let visible = rail.trimmedPath(from: start, to: 1)
            context.stroke(visible, with: .color(tint.opacity(0.34 * fade)), lineWidth: 0.8)
            let head = min(1, max(start, (phase - offset) * 1.35 + release))
            if head > start {
                let arc = rail.trimmedPath(from: max(start, head - 0.19), to: head)
                let strength = fade * min(1, 8 * (1 - head))
                context.stroke(arc, with: .color(tint.opacity(0.48 * strength)), lineWidth: 1.25)
                if let point = arc.currentPoint {
                    let light = Gradient(colors: [tint.opacity(0.6 * strength), .clear])
                    let glow = CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14)
                    context.fill(Path(ellipseIn: glow), with: .radialGradient(light, center: point,
                                                                             startRadius: 0, endRadius: 7))
                    context.fill(Path(ellipseIn: glow.insetBy(dx: 5.5, dy: 5.5)),
                                 with: .color(tint.opacity(strength)))
                }
            }
        }
    }

    // Sample the trajectory backward from this frame. Both ribbons meet their
    // own wingtip during launch, banking and departure, even at a lower frame rate.
    private func drawWake(in context: GraphicsContext, route: RefreshFlightPath, elapsed: Double, exit: Double) {
        let history = min(0.22, elapsed)
        let samples = 14
        var previous = route.pose(at: elapsed - history,
                                  exit: max(0, exit - history / VAUAnimation.snappyDuration))
        for i in 1...samples {
            let fraction = Double(i) / Double(samples)
            let age = (1 - fraction) * history
            let pose = route.pose(at: elapsed - age,
                                  exit: max(0, exit - age / VAUAnimation.snappyDuration))
            for side in [-1.0, 1.0] {
                let a = previous.wingtip(side)
                let b = pose.wingtip(side)
                let length = hypot(b.x - a.x, b.y - a.y)
                guard length > 0.08 else { continue }
                let ribbon = Path { p in
                    p.move(to: a)
                    p.addLine(to: b)
                }
                let strength = fraction * min(1, length / 1.3)
                let tint = side < 0 ? palette.accentBlue : palette.primaryInk
                context.stroke(ribbon, with: .color(tint.opacity(0.72 * strength)),
                               style: StrokeStyle(lineWidth: 0.5 + 1.25 * fraction, lineCap: .round))
            }
            previous = pose
        }
    }

    private func drawWave(in context: GraphicsContext, span: CGFloat, tip: CGPoint, elapsed: Double) {
        let path = Path { path in
            for i in 0...96 {
                let x = span * Double(i - 48) / 48
                let u = (x - tip.x) / span
                let crest = tip.y * exp(-16 * u * u - elapsed * 10)
                let front = abs(u) - elapsed * 1.8
                let ripple = 6 * sin(15 * front) * exp(-23 * front * front - elapsed * 2.5)
                    * min(1, elapsed * 16)
                let point = CGPoint(x: x, y: crest + ripple)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        let waveFront = elapsed * 1.8 * span
        let energy = min(1, elapsed * 22) * exp(-elapsed * 4)
        let line = Gradient(colors: [.clear, palette.secondaryInk.opacity(0.5), .clear])
        context.stroke(path, with: .linearGradient(line, startPoint: CGPoint(x: -span, y: 0),
                                                    endPoint: CGPoint(x: span, y: 0)), lineWidth: 1)
        if energy > 0.01 {
            let glint = Gradient(colors: [.clear, palette.accentBlue.opacity(energy), .clear])
            for side in [-1.0, 1.0] {
                let x = tip.x + side * waveFront
                context.stroke(path, with: .linearGradient(glint, startPoint: CGPoint(x: x - 14, y: 0),
                                                           endPoint: CGPoint(x: x + 14, y: 0)), lineWidth: 1.5)
            }
        }
    }
}
