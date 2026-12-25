import SwiftUI

/// A flypast on the three parallel axes of the VAA mark. The plane and the
/// ink behind it share a clock, so a dropped frame cannot separate them.
public struct VAALaunchArtwork: View, Animatable {
    @Environment(\.vauPalette) private var palette
    private let markWidth: CGFloat
    public var animatableData: Double

    public init(markWidth: CGFloat, elapsed: TimeInterval) {
        self.markWidth = markWidth
        self.animatableData = elapsed
    }

    public var body: some View {
        let time = animatableData
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            let scale = markWidth / LaunchPass.width
            context.scaleBy(x: scale, y: scale)
            let mark = context.resolve(Image("RefreshVAAMark", bundle: .module))
            let aircraft = context.resolve(Image("RefreshJet", bundle: .module))

            // Put the vapor behind the ink and let the aircraft cross in front.
            for pass in LaunchPass.allCases {
                drawTrails(in: context, pass: pass, time: time)
            }
            drawSignature(in: context, image: mark, time: time)
            for pass in LaunchPass.allCases {
                drawAircraft(in: context, image: aircraft, pass: pass, time: time)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawSignature(in context: GraphicsContext, image: GraphicsContext.ResolvedImage, time: Double) {
        let height = LaunchPass.height
        let bounds = CGRect(x: -LaunchPass.width / 2, y: -height / 2, width: LaunchPass.width, height: height)
        var ink = context
        let settle = max(0, time - LaunchPass.lastStroke)
        let scale = 1 + 0.056 * sin(17 * settle) * exp(-7 * settle)
        ink.scaleBy(x: scale, y: scale)
        var logo = image
        if time < LaunchPass.lastStroke {
            for pass in LaunchPass.allCases {
                let progress = pass.strokeProgress(at: time)
                guard progress > 0 else { continue }
                var stroke = ink
                stroke.clip(to: pass.inkRegion)
                let edge = bounds.maxY - height * progress
                stroke.clip(to: Path(CGRect(x: bounds.minX, y: edge, width: bounds.width, height: height)))
                let blue = palette.accentBlue.opacity(min(1, (1 - progress) * 4))
                logo.shading = .color(palette.primaryInk)
                stroke.draw(logo, in: bounds)
                logo.shading = .linearGradient(Gradient(colors: [blue, .clear]),
                                               startPoint: CGPoint(x: 0, y: edge),
                                               endPoint: CGPoint(x: 0, y: edge + 21))
                stroke.draw(logo, in: bounds)
            }
        } else {
            logo.shading = .color(palette.primaryInk)
            ink.draw(logo, in: bounds)
            let sweep = settle / VAUAnimation.smoothDuration
            guard sweep < 1 else { return }
            // A narrow reflection crosses all three letters as one surface.
            let x = (sweep - 0.5) * (bounds.width + 112)
            let shine = Gradient(colors: [.clear, palette.accentBlue.opacity(0.24),
                                          palette.accentBlue, palette.primaryInk, .clear])
            logo.shading = .linearGradient(shine, startPoint: CGPoint(x: x - 14, y: -12),
                                           endPoint: CGPoint(x: x + 14, y: 12))
            ink.draw(logo, in: bounds)
        }
    }

    private func drawTrails(in context: GraphicsContext, pass: LaunchPass, time: Double) {
        let age = time - pass.delay
        guard age > 0, age < LaunchPass.flightTime + LaunchPass.trailTime else { return }
        let from = max(0, age - LaunchPass.trailTime)
        let to = min(age, LaunchPass.flightTime)
        let fade = min(1, age / 0.16, (to - from) / 0.14)
        let samples = 18
        let poses = (0...samples).map { step in
            pass.pose(at: from + (to - from) * Double(step) / Double(samples))
        }
        for side in [-1.0, 1.0] {
            let trace = Path { path in
                path.addLines(poses.map { $0.wingtip(side) })
            }
            var ribbon = trace
            for step in (0...samples).reversed() {
                let t = Double(step) / Double(samples)
                ribbon.addLine(to: poses[step].wingtip(side * (1 - 0.55 * sin(t * .pi))))
            }
            ribbon.closeSubpath()
            let start = poses[0].wingtip(side)
            let end = poses[samples].wingtip(side)
            let tint = side < 0 ? palette.accentBlue : palette.primaryInk
            let mist = Gradient(colors: [.clear, tint.opacity(0.16 * fade), tint.opacity(0.04 * fade)])
            context.fill(ribbon, with: .linearGradient(mist, startPoint: start, endPoint: end))
            let line = Gradient(colors: [.clear, tint.opacity(0.36 * fade), tint.opacity(0.9 * fade)])
            context.stroke(trace, with: .linearGradient(line, startPoint: start, endPoint: end), lineWidth: 1.1)
        }
    }

    private func drawAircraft(in context: GraphicsContext, image: GraphicsContext.ResolvedImage,
                              pass: LaunchPass, time: Double) {
        let age = time - pass.delay
        guard age >= 0, age < LaunchPass.flightTime else { return }
        let pose = pass.pose(at: age)
        var layer = context
        layer.opacity *= min(1, age / 0.11, (LaunchPass.flightTime - age) / 0.15)
        layer.translateBy(x: pose.x, y: pose.y)
        layer.rotate(by: .radians(pose.angle))

        let light = Gradient(colors: [palette.accentBlue.opacity(0.58), .clear])
        layer.fill(Path(ellipseIn: CGRect(x: -9, y: -9, width: 18, height: 18)),
                   with: .radialGradient(light, center: .zero, startRadius: 0, endRadius: 9))
        var jet = image
        jet.shading = .color(palette.primaryInk)
        layer.draw(jet, in: pose.imageRect)
    }
}

enum LaunchPass: Int, CaseIterable {
    case lead, center, right

    static let width: CGFloat = 148
    static let height = width * 439 / 1042
    static let approach = 0.40
    static let crossing = 0.26
    static let climb = 0.43
    static let flightTime = approach + crossing + climb
    static let trailTime = 0.22
    static var lastStroke: Double { right.delay + approach + crossing }

    // The V and first A share a narrow gap. Stagger those aircraft further
    // apart so the following nose clears the preceding wing.
    var delay: Double {
        switch self {
        case .lead: 0
        case .center: 4 * VAUAnimation.staggerStepSeconds
        case .right: 6 * VAUAnimation.staggerStepSeconds
        }
    }

    // The paths in the 1042 × 439 SVG overlap in x. Separate the V from
    // the first A along their diagonal gap and split the As at their stems.
    var inkRegion: Path {
        let corners: [CGPoint]
        switch self {
        case .lead:
            corners = [point(0, 0), point(511, 0), point(140, 439), point(0, 439)]
        case .center:
            corners = [point(511, 0), point(658, 0), point(658, 439), point(140, 439)]
        case .right:
            corners = [point(658, 0), point(1042, 0), point(1042, 439), point(658, 439)]
        }
        return Path { path in
            path.addLines(corners)
            path.closeSubpath()
        }
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: (x - 521) * Self.width / 1042, y: (y - 219.5) * Self.width / 1042)
    }

    func strokeProgress(at time: TimeInterval) -> Double {
        min(1, max(0, (time - delay - Self.approach) / Self.crossing))
    }

    /// All three paths have the same velocity through the logo. The arrival
    /// and departure control points inherit it at both ends of the straight.
    func pose(at age: Double) -> FlightPose {
        let entry: CGPoint
        let start: CGPoint
        let departure: CGPoint
        let end: CGPoint
        switch self {
        case .lead:
            entry = point(65, 439)
            start = CGPoint(x: -177, y: 118)
            departure = CGPoint(x: 22, y: -168)
            end = CGPoint(x: -136, y: -264)
        case .center:
            entry = point(215, 439)
            start = CGPoint(x: -167, y: 144)
            departure = CGPoint(x: 69, y: -158)
            end = CGPoint(x: 86, y: -288)
        case .right:
            entry = point(608, 439)
            start = CGPoint(x: -139, y: 177)
            departure = CGPoint(x: 194, y: -119)
            end = CGPoint(x: 285, y: -151)
        }

        let velocity = CGVector(dx: Self.width * 371 / 1042 / Self.crossing, dy: -Self.height / Self.crossing)
        let exit = CGPoint(x: entry.x + velocity.dx * Self.crossing, y: -entry.y)
        let climb = max(0, (age - Self.approach - Self.crossing) / Self.climb)
        let tail: CGPoint
        let heading: CGFloat
        if age < Self.approach {
            let t = age / Self.approach
            let control = CGPoint(x: entry.x - velocity.dx * Self.approach / 2,
                                  y: entry.y - velocity.dy * Self.approach / 2)
            tail = FlightTrack.point(from: start, via: control, to: entry, at: t)
            heading = atan2((control.y - start.y) * (1 - t) + (entry.y - control.y) * t,
                            (control.x - start.x) * (1 - t) + (entry.x - control.x) * t)
        } else if climb == 0 {
            let t = age - Self.approach
            tail = CGPoint(x: entry.x + velocity.dx * t, y: entry.y + velocity.dy * t)
            heading = atan2(velocity.dy, velocity.dx)
        } else {
            let control = CGPoint(x: exit.x + velocity.dx * Self.climb / 3, y: exit.y + velocity.dy * Self.climb / 3)
            let a = FlightTrack.point(from: exit, via: control, to: departure, at: climb)
            let b = FlightTrack.point(from: control, via: departure, to: end, at: climb)
            tail = CGPoint(x: a.x + (b.x - a.x) * climb, y: a.y + (b.y - a.y) * climb)
            heading = atan2(b.y - a.y, b.x - a.x)
        }
        let approach = min(1, age / Self.approach)
        let span = 20 + 15 * approach - 18 * climb - 5 * sin(.pi * climb)
        return FlightPose(x: tail.x, y: tail.y, angle: heading + .pi / 2, wingspan: span)
    }
}
