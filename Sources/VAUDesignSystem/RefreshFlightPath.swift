import SwiftUI

/// Aircraft coordinates are relative to the lower edge of the VAA monogram.
/// The origin of each pose is the tail, and zero rotation points up.
struct FlightPose {
    var x, y, angle, wingspan: CGFloat

    var imageRect: CGRect {
        CGRect(x: -wingspan / 2, y: -wingspan * 0.81 - 2, width: wingspan, height: wingspan * 0.81)
    }

    func wingtip(_ side: CGFloat) -> CGPoint {
        // Outermost points of the 64 × 52 jet SVG are at (1,41) and (63,41).
        let dx = side * wingspan * 31 / 64
        let dy = imageRect.minY + imageRect.height * 41 / 52
        return CGPoint(x: x + dx * cos(angle) - dy * sin(angle),
                       y: y + dx * sin(angle) + dy * cos(angle))
    }
}

struct RefreshFlightPath {
    let tip: CGPoint
    let progress: CGFloat
    let depth: CGFloat
    let followsCircuit: Bool
    let duration: Double
    private let controls: [CGPoint]

    init(size: CGSize, tip: CGPoint, progress: CGFloat, pull: FlightRefreshState, reduceMotion: Bool) {
        self.tip = tip
        self.progress = progress
        depth = reduceMotion ? 0 : pull.depth
        followsCircuit = !reduceMotion && pull.followsCircuit
        duration = pull.launchDuration
        guard depth > 0 else {
            controls = []
            return
        }

        // The second turn passes higher than the first. Project it into the
        // shrinking header on rebound while keeping the tail anchored to the A.
        let stretch = 1 - exp(-max(0, depth - 1) * 2)
        let width = min(1 + 0.22 * stretch, max(0.2, (size.width - 54) / 216))
        let above = min(1 + 0.30 * stretch, max(0.12, (size.height - 60) / 116))
        let below = min(1 + 0.26 * stretch, max(0.25, (size.height - 18) / 128))
        controls = [
            tip,
            CGPoint(x: tip.x + 25 * above, y: tip.y - 30 * above),
            CGPoint(x: 95 * width, y: tip.y - 32 * above),
            CGPoint(x: 98 * width, y: tip.y + 13 * below),
            CGPoint(x: 35 * width, y: tip.y + 57 * below),
            CGPoint(x: -42 * width, y: tip.y + 63 * below),
            CGPoint(x: -102 * width, y: tip.y + 46 * below),
            CGPoint(x: -94 * width, y: tip.y - 2 * above),
            CGPoint(x: -24 * width, y: tip.y - 54 * above),
            CGPoint(x: 48 * width, y: tip.y - 56 * above),
            CGPoint(x: 82 * width, y: tip.y - 48 * above)
        ]
    }

    func distance(at elapsed: Double) -> CGFloat {
        let start = min(1, depth)
        guard followsCircuit else { return start }
        let t = min(1, elapsed / duration)
        return start + (1 - start) * t * t * (3 - 2 * t)
    }

    // Adjacent quadratic curves meet halfway between their controls. Their
    // tangent is shared, so the nose never snaps around at a segment join.
    func circuit(at distance: CGFloat) -> FlightPose {
        let count = controls.count - 2
        let position = min(1, max(0, distance)) * CGFloat(count)
        let index = min(count, Int(position) + 1)
        let t = position - CGFloat(index - 1)
        let b = controls[index]
        let a = index == 1 ? tip : midpoint(controls[index - 1], b)
        let c = index == count ? controls[index + 1] : midpoint(b, controls[index + 1])
        let point = FlightTrack.point(from: a, via: b, to: c, at: t)
        let dx = (1 - t) * (b.x - a.x) + t * (c.x - b.x)
        let dy = (1 - t) * (b.y - a.y) + t * (c.y - b.y)
        let bank = abs(dy) / max(1, hypot(dx, dy))
        let span = 19 + min(1, distance * 6) * (5 - 8 * bank)
        return FlightPose(x: point.x, y: point.y, angle: atan2(dy, dx) + .pi / 2, wingspan: span)
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    func pose(at elapsed: Double, exit: CGFloat) -> FlightPose {
        let t = min(1, elapsed / duration)
        let launch = t * t * (3 - 2 * t)
        let cruise = max(0, elapsed - duration)
        let accelerate = exit * exit
        var jet: FlightPose
        if followsCircuit {
            jet = circuit(at: distance(at: elapsed))
            // At full extension the loop is already drawn. Give the aircraft
            // forward velocity even when no turn remains to fly.
            jet.x += 23 * launch * pow(min(1, depth), 4)
            jet.y -= 4 * sin(launch * .pi)
        } else {
            let rest = FlightPose(x: tip.x, y: tip.y, angle: 40 * .pi / 180, wingspan: 11 + 8 * progress)
            let start = depth > 0 ? circuit(at: depth) : rest
            let bank = sin(.pi * launch)
            jet = FlightPose(
                x: start.x + (tip.x + 56 - start.x) * launch,
                y: start.y + (tip.y + 3 - start.y) * launch - 8 * bank,
                angle: start.angle * (1 - launch) + (89 * launch + 17 * bank) * .pi / 180,
                wingspan: start.wingspan + (22 - start.wingspan) * launch - 5 * bank
            )
        }
        jet.x += 2 * sin(cruise * 2.4) + 66 * accelerate
        jet.y += 2 * sin(cruise * 3.1) - 23 * accelerate
        jet.angle += (3 * sin(cruise * 2.4) - 24 * accelerate) * .pi / 180
        return jet
    }
}
