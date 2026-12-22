import MapKit
import Network
import SwiftUI
import VAUDesignSystem

struct LoginFlightMap: View {
    @Environment(\.vauPalette) private var palette
    @State private var connected = true

    let topInset: CGFloat
    let departing: Bool
    let animateEntrance: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let overview = LoginFlightPath.framing(size: size, topInset: topInset, approaching: false)
            let closeUp = LoginFlightPath.framing(size: size, topInset: topInset, approaching: true)
            ZStack {
                Color(white: 0.07)
                if connected {
                    SatelliteView(overview: overview, closeUp: closeUp, departing: departing,
                                  animateEntrance: animateEntrance)
                } else {
                    FlightTrace(rect: overview, departing: departing, animateEntrance: false)
                }
            }
            .overlay(alignment: .bottom) {
                // Only blend the very edge, below the native attribution.
                LinearGradient(colors: [palette.canvas.opacity(0), palette.canvas],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 7)
                    .allowsHitTesting(false)
            }
            .clipped()
        }
        .task {
            let monitor = NWPathMonitor()
            defer { monitor.cancel() }
            for await path in monitor {
                connected = path.status == .satisfied
            }
        }
    }
}

private struct SatelliteView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let overview: MKMapRect
    let closeUp: MKMapRect
    let departing: Bool
    let animateEntrance: Bool

    @State private var position: MapCameraPosition
    @State private var visibleRect: MKMapRect?
    @State private var following = false

    init(overview: MKMapRect, closeUp: MKMapRect, departing: Bool, animateEntrance: Bool) {
        self.overview = overview
        self.closeUp = closeUp
        self.departing = departing
        self.animateEntrance = animateEntrance
        _position = State(initialValue: .rect(overview))
    }

    var body: some View {
        Map(position: $position, interactionModes: []) {}
            .mapStyle(.imagery(elevation: .flat))
            .mapControls {}
            .environment(\.colorScheme, .dark)
            .onMapCameraChange(frequency: .continuous) { context in
                visibleRect = context.rect
            }
            .overlay {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.8), location: 0),
                    .init(color: .black.opacity(0.54), location: 0.24),
                    .init(color: .black.opacity(0.12), location: 0.46),
                    .init(color: .black.opacity(0.08), location: 0.78),
                    .init(color: .black.opacity(0.34), location: 0.9),
                    .init(color: .clear, location: 0.95)
                ], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            }
            .overlay {
                FlightTrace(rect: visibleRect ?? overview, departing: departing, animateEntrance: animateEntrance)
            }
            .onChange(of: MapCameraPosition.rect(overview)) {
                position = .rect(following ? closeUp : overview)
            }
            .task(id: departing) {
                if departing && !reduceMotion {
                    // Let the aircraft clear the runway before following the turn.
                    do { try await Task.sleep(for: .milliseconds(1050)) } catch { return }
                    following = true
                    withAnimation(.easeInOut(duration: 1.16)) { position = .rect(closeUp) }
                } else {
                    following = false
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.52)) { position = .rect(overview) }
                }
            }
    }
}

private struct FlightTrace: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rect: MKMapRect
    let departing: Bool
    let animateEntrance: Bool
    @State private var progress: Double
    @State private var opacity = 1.0

    init(rect: MKMapRect, departing: Bool, animateEntrance: Bool) {
        self.rect = rect
        self.departing = departing
        self.animateEntrance = animateEntrance
        _progress = State(initialValue: animateEntrance && !departing ? 0.04 : LoginFlightPath.ready)
    }

    var body: some View {
        FlightDrawing(rect: rect, progress: reduceMotion ? LoginFlightPath.ready : progress)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: departing) {
                guard !reduceMotion else {
                    progress = LoginFlightPath.ready
                    opacity = 1
                    return
                }
                if departing {
                    opacity = 1
                    withAnimation(.timingCurve(0.38, 0.04, 0.46, 1, duration: 2.18)) { progress = 1 }
                } else if progress == 1 {
                    // A failed request resets the shot without flying backwards.
                    opacity = 0
                    progress = LoginFlightPath.ready
                    do { try await Task.sleep(for: .milliseconds(270)) } catch { return }
                    withAnimation(.easeIn(duration: 0.28)) { opacity = 1 }
                } else if animateEntrance {
                    withAnimation(.smooth(duration: 1.28)) { progress = LoginFlightPath.ready }
                }
            }
    }
}

/// Keep the view-space aircraft at a readable size as the ground moves.
private struct FlightDrawing: View, Animatable {
    var rect: MKMapRect
    var progress: Double
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard rect.width > 0, rect.height > 0 else { return }
            func project(_ t: Double) -> CGPoint {
                let point = LoginFlightPath.point(at: t)
                return CGPoint(x: (point.x - rect.minX) / rect.width * size.width,
                               y: (point.y - rect.minY) / rect.height * size.height)
            }
            let start = project(0)
            let end = project(1)
            let plane = project(progress)
            let previous = project(progress - 0.002)
            let next = project(progress + 0.002)
            let heading = atan2(next.y - previous.y, next.x - previous.x)
            let touchdown = min(1, max(0, (progress - 0.91) / 0.09))
            let lift = min(1, max(0, (progress - LoginFlightPath.rotation) / 0.24))

            var track = Path()
            var flown = Path()
            track.move(to: start)
            flown.move(to: start)
            for index in 1...72 {
                let t = Double(index) / 72
                let p = project(t)
                track.addLine(to: p)
                if t < progress { flown.addLine(to: p) }
            }
            flown.addLine(to: plane)
            context.stroke(track, with: .color(.black.opacity(0.42)), lineWidth: 4)
            context.stroke(track, with: .color(.white.opacity(0.68)), lineWidth: 1.6)
            context.stroke(flown, with: .color(.white), lineWidth: 2.7)

            let scale = 0.61 + 0.16 * lift
            if lift > 0 && touchdown < 1 {
                // Sample the flown path along each engine, including through the bank.
                for side: CGFloat in [-1, 1] {
                    var wake = Path()
                    var head = plane
                    for step in 0...24 {
                        let t = progress - Double(step) * 0.009
                        let p = project(t)
                        let q = project(t - 0.002)
                        let angle = atan2(p.y - q.y, p.x - q.x)
                        let offset = side * 10 * scale
                        let trail = CGPoint(x: p.x - offset * sin(angle), y: p.y + offset * cos(angle))
                        if step == 0 {
                            wake.move(to: trail)
                        } else {
                            wake.addLine(to: trail)
                        }
                        head = trail
                        if hypot(p.x - plane.x, p.y - plane.y) > 72 { break }
                    }
                    let colors = Gradient(colors: [.white.opacity(0.82 * lift * (1 - touchdown)), .clear])
                    context.stroke(wake, with: .linearGradient(colors, startPoint: plane, endPoint: head), lineWidth: 1.4)
                }
            }

            var aircraft = context
            aircraft.translateBy(x: plane.x, y: plane.y)
            aircraft.rotate(by: .radians(heading + .pi / 2))
            aircraft.opacity = min(1, progress / 0.22) * (1 - touchdown)
            let bank = sin(lift * .pi) * 0.13
            aircraft.scaleBy(x: scale * (1 - bank), y: scale)
            drawJet(in: aircraft, lift: lift)

            let gold = Color(red: 1, green: 0.82, blue: 0.16)
            func sign(_ code: String, symbol: String, at point: CGPoint, opacity: Double) {
                var layer = context
                layer.translateBy(x: point.x, y: point.y)
                layer.opacity = opacity
                let plate = Path(roundedRect: CGRect(x: -32, y: -13, width: 64, height: 26), cornerRadius: 6)
                layer.fill(plate, with: .color(.black.opacity(0.94)))
                layer.stroke(plate, with: .color(gold), lineWidth: 1.5)
                layer.draw(Text(verbatim: code).font(.system(size: 14, weight: .bold)).foregroundColor(gold),
                           at: CGPoint(x: 9, y: 0))
                layer.draw(Text(Image(systemName: symbol)).font(.system(size: 12, weight: .bold)).foregroundColor(gold),
                           at: CGPoint(x: -18, y: 0))
            }
            sign("SGN", symbol: "airplane.departure", at: start, opacity: 1 - lift)
            sign("VAU", symbol: "graduationcap.fill", at: end, opacity: 1)
        }
    }

    private func drawJet(in context: GraphicsContext, lift: Double) {
        var aircraft = context
        aircraft.addFilter(.shadow(color: .black.opacity(0.82), radius: 2 + 3 * lift, x: 1, y: 2 + 6 * lift))
        aircraft.drawLayer { layer in
            for side: CGFloat in [-1, 1] {
                var half = layer
                half.scaleBy(x: side, y: 1)
                let wing = Path { p in
                    p.move(to: .init(x: -0.25, y: -30))
                    p.addCurve(to: .init(x: 3, y: -19), control1: .init(x: 2, y: -30), control2: .init(x: 3, y: -24))
                    for (x, y) in [(3,-9),(28,6),(28,9),(3,2),(2,18),(10,24),(10,26),(1,24),(0,27),(-1,24)] {
                        p.addLine(to: .init(x: x, y: y))
                    }
                    p.closeSubpath()
                }
                half.fill(wing, with: .color(.white))
                half.fill(Path(roundedRect: .init(x: 8, y: -9, width: 3.5, height: 9), cornerRadius: 1.6), with: .color(.white))
            }
        }
    }
}
