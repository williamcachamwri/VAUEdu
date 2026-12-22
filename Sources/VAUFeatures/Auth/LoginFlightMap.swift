import MapKit
import Network
import SwiftUI

struct LoginFlightMap: View {
    @State private var connected = true

    let departing: Bool
    let animateEntrance: Bool
    let pull: Binding<CGFloat>

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let overview = LoginFlightPath.framing(size: size, approaching: false)
            let closeUp = LoginFlightPath.framing(size: size, approaching: true)
            ZStack {
                Color(red: 0.075, green: 0.10, blue: 0.13)
                if connected {
                    DepartureChart(overview: overview, closeUp: closeUp, departing: departing,
                                  animateEntrance: animateEntrance, pull: pull)
                } else {
                    FlightTrace(rect: overview, departing: departing, animateEntrance: false, pull: pull)
                }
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

private struct DepartureChart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let overview: MKMapRect
    let closeUp: MKMapRect
    let departing: Bool
    let animateEntrance: Bool
    let pull: Binding<CGFloat>

    @State private var position: MapCameraPosition
    @State private var visibleRect: MKMapRect?
    @State private var following = false

    init(overview: MKMapRect, closeUp: MKMapRect, departing: Bool, animateEntrance: Bool, pull: Binding<CGFloat>) {
        self.overview = overview
        self.closeUp = closeUp
        self.departing = departing
        self.animateEntrance = animateEntrance
        self.pull = pull
        _position = State(initialValue: .rect(overview))
    }

    var body: some View {
        Map(position: $position, interactionModes: []) {}
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {}
            .environment(\.colorScheme, .dark)
            .onMapCameraChange(frequency: .continuous) { context in
                visibleRect = context.rect
            }
            .overlay {
                // A quiet ink wash leaves the lower map credits unobstructed.
                LinearGradient(stops: [
                    .init(color: Color(red: 0.02, green: 0.07, blue: 0.12).opacity(0.32), location: 0),
                    .init(color: .black.opacity(0.16), location: 0.76),
                    .init(color: .clear, location: 0.88)
                ], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            }
            .overlay {
                // Only the overlay reads the camera and finger samples.
                FlightTrace(rect: overview, visibleRect: $visibleRect, departing: departing,
                            animateEntrance: animateEntrance, pull: pull)
            }
            .onChange(of: MapCameraPosition.rect(overview)) {
                position = .rect(following ? closeUp : overview)
            }
            .task(id: departing) {
                if departing && !reduceMotion {
                    // Let the aircraft clear the runway before following the turn.
                    do { try await Task.sleep(for: .milliseconds(780)) } catch { return }
                    following = true
                    withAnimation(.easeInOut(duration: 0.97)) { position = .rect(closeUp) }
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
    @Binding var visibleRect: MKMapRect?
    let departing: Bool
    let animateEntrance: Bool
    @Binding var pull: CGFloat
    @State private var progress: Double
    @State private var opacity = 1.0

    init(rect: MKMapRect, visibleRect: Binding<MKMapRect?> = .constant(nil),
         departing: Bool, animateEntrance: Bool, pull: Binding<CGFloat>) {
        self.rect = rect
        _visibleRect = visibleRect
        self.departing = departing
        self.animateEntrance = animateEntrance
        _pull = pull
        _progress = State(initialValue: animateEntrance && !departing ? 0.04 : LoginFlightPath.ready)
    }

    var body: some View {
        FlightDrawing(rect: visibleRect ?? rect, progress: reduceMotion ? LoginFlightPath.ready : progress)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: abs(pull)) { _, amount in
                guard !reduceMotion, !departing else { return }
                progress = LoginFlightPath.ready + 0.24 * amount
            }
            .task(id: departing) {
                guard !reduceMotion else {
                    progress = LoginFlightPath.ready
                    opacity = 1
                    return
                }
                if departing {
                    opacity = 1
                    withAnimation(.timingCurve(0.38, 0.04, 0.46, 1, duration: 1.76)) { progress = 1 }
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
            func screenPoint(_ point: MKMapPoint) -> CGPoint {
                return CGPoint(x: (point.x - rect.minX) / rect.width * size.width,
                               y: (point.y - rect.minY) / rect.height * size.height)
            }
            func project(_ t: Double) -> CGPoint {
                screenPoint(LoginFlightPath.point(at: t))
            }
            let start = screenPoint(LoginFlightPath.threshold)
            let end = screenPoint(LoginFlightPath.campus)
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
            for (t, point) in LoginFlightPath.track.dropFirst() {
                let p = screenPoint(point)
                track.addLine(to: p)
                if t < progress { flown.addLine(to: p) }
            }
            flown.addLine(to: plane)
            let blue = Color(red: 0.44, green: 0.74, blue: 1)
            context.stroke(track, with: .color(.white.opacity(0.72)),
                           style: StrokeStyle(lineWidth: 1.65, lineCap: .round, dash: [2, 5]))
            context.stroke(flown, with: .color(.black.opacity(0.34)), lineWidth: 4)
            context.stroke(flown, with: .color(.white), lineWidth: 2.3)

            for point in [start, end] {
                let dot = Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
                context.stroke(dot, with: .color(.black.opacity(0.36)), lineWidth: 4)
                context.fill(dot, with: .color(point == start ? .white : blue))
                context.stroke(dot, with: .color(.white), lineWidth: 2)
            }

            let scale = 0.65 + 0.13 * lift
            if lift > 0 && touchdown < 1 {
                // Sample the flown path along each engine, including through the bank.
                var left = Path()
                var right = Path()
                var leftEnd = plane
                var rightEnd = plane
                let offset = 10 * scale
                for step in 0...24 {
                    let t = progress - Double(step) * 0.009
                    let p = project(t)
                    let q = project(t - 0.002)
                    let angle = atan2(p.y - q.y, p.x - q.x)
                    let dx = offset * sin(angle)
                    let dy = offset * cos(angle)
                    leftEnd = CGPoint(x: p.x + dx, y: p.y - dy)
                    rightEnd = CGPoint(x: p.x - dx, y: p.y + dy)
                    if step == 0 {
                        left.move(to: leftEnd)
                        right.move(to: rightEnd)
                    } else {
                        left.addLine(to: leftEnd)
                        right.addLine(to: rightEnd)
                    }
                    if hypot(p.x - plane.x, p.y - plane.y) > 72 { break }
                }
                let colors = Gradient(colors: [.white.opacity(0.82 * lift * (1 - touchdown)), .clear])
                context.stroke(left, with: .linearGradient(colors, startPoint: plane, endPoint: leftEnd), lineWidth: 1.4)
                context.stroke(right, with: .linearGradient(colors, startPoint: plane, endPoint: rightEnd), lineWidth: 1.4)
            }

            var aircraft = context
            aircraft.translateBy(x: plane.x, y: plane.y)
            aircraft.rotate(by: .radians(heading + .pi / 2))
            aircraft.opacity = min(1, progress / 0.22) * (1 - touchdown)
            let bank = sin(lift * .pi) * 0.13
            aircraft.scaleBy(x: scale * (1 - bank), y: scale)
            drawJet(in: aircraft, lift: lift)
        }
    }

    private static let wing = Path { p in
        p.move(to: .init(x: -0.25, y: -30))
        p.addCurve(to: .init(x: 3, y: -19), control1: .init(x: 2, y: -30), control2: .init(x: 3, y: -24))
        for (x, y) in [(3,-9),(28,6),(28,9),(3,2),(2,18),(10,24),(10,26),(1,24),(0,27),(-1,24)] {
            p.addLine(to: .init(x: x, y: y))
        }
        p.closeSubpath()
    }
    private static let engine = Path(roundedRect: .init(x: 8, y: -9, width: 3.5, height: 9), cornerRadius: 1.6)

    private func drawJet(in context: GraphicsContext, lift: Double) {
        var aircraft = context
        aircraft.addFilter(.shadow(color: .black.opacity(0.82), radius: 2 + 3 * lift, x: 1, y: 2 + 6 * lift))
        aircraft.drawLayer { layer in
            for side: CGFloat in [-1, 1] {
                var half = layer
                half.scaleBy(x: side, y: 1)
                half.fill(Self.wing, with: .color(.white))
                half.fill(Self.engine, with: .color(.white))
            }
        }
    }
}
