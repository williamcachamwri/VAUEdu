import MapKit
import Network
import SwiftUI

/// A decorative route on Apple's map, independent of the student's location.
public struct FlightChart: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launched = false
    @State private var endpoints: [CGPoint] = []
    @State private var connected = false

    public enum Route: String, CaseIterable {
        case manila = "MNL", hanoi = "HAN", hongKong = "HKG"

        var arrival: CLLocationCoordinate2D {
            switch self {
            case .manila: .init(latitude: 14.51, longitude: 121.02)
            case .hanoi: .init(latitude: 21.22, longitude: 105.81)
            case .hongKong: .init(latitude: 22.31, longitude: 113.91)
            }
        }

        static let origin = CLLocationCoordinate2D(latitude: 10.82, longitude: 106.65)

        var region: MKCoordinateRegion {
            let a = Self.origin
            let b = arrival
            return MKCoordinateRegion(
                center: .init(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2),
                span: .init(latitudeDelta: abs(a.latitude - b.latitude) + 12,
                            longitudeDelta: abs(a.longitude - b.longitude) + 8)
            )
        }
    }

    private let route: Route
    private let progress: CGFloat

    public init(route: Route = .manila, progress: CGFloat = 0.52) {
        self.route = route
        self.progress = min(1, max(0, progress))
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                if connected {
                    appleMap
                } else {
                    let projection = ChartProjection(region: route.region, size: geometry.size)
                    Coastline(projection: projection)
                    routeOverlay(from: projection.point(Route.origin), to: projection.point(route.arrival))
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

    private var appleMap: some View {
        MapReader { proxy in
            Map(initialPosition: .region(route.region), interactionModes: []) {}
                .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                .mapControls {}
                .onMapCameraChange { _ in
                    // Read the actual projection, including safe area and aspect ratio.
                    if let a = proxy.convert(Route.origin, to: .local),
                       let b = proxy.convert(route.arrival, to: .local) {
                        endpoints = [a, b]
                    }
                }
                .overlay {
                    if endpoints.count == 2 {
                        routeOverlay(from: endpoints[0], to: endpoints[1])
                    }
                }
                .id(route)
        }
    }

    private func routeOverlay(from a: CGPoint, to b: CGPoint) -> some View {
        let control = CGPoint(x: (a.x + b.x) / 2 + (a.y - b.y) * 0.36,
                              y: (a.y + b.y) / 2 - (b.x - a.x) * 0.34)
        return ZStack {
            ForEach([42, 84, 126], id: \.self) { radius in
                Circle()
                    .strokeBorder(palette.accentBlue.opacity(0.22), lineWidth: 0.7)
                    .background(palette.accentBlue.opacity(0.038), in: Circle())
                    .frame(width: CGFloat(radius * 2), height: CGFloat(radius * 2))
                    .position(b)
            }
            FlightTrack(start: a, end: b, control: control, progress: launched || reduceMotion ? progress : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: launched)
                .onAppear { launched = true }
                .foregroundStyle(palette.accentBlue)
                .animation(reduceMotion ? nil : .smooth(duration: 0.65), value: progress)
            airport("SGN").position(x: a.x, y: a.y + 23)
            airport(route.rawValue).position(x: b.x, y: b.y - 28)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func airport(_ code: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "airplane").font(.system(size: 10))
            Text(code).font(.system(size: 12, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(palette.accentBlue)
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(palette.canvas, in: .rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(palette.accentBlue, lineWidth: 1) }
        .fixedSize()
    }
}

/// Fit the same MapKit region without a tile service when the device is offline.
struct ChartProjection {
    let transform: CGAffineTransform

    init(region: MKCoordinateRegion, size: CGSize) {
        let center = MKMapPoint(region.center)
        let corner = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude + region.span.latitudeDelta / 2,
            longitude: region.center.longitude + region.span.longitudeDelta / 2
        ))
        let scale = min(size.width / (corner.x - center.x), size.height / (center.y - corner.y)) / 2
        transform = CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
            .scaledBy(x: scale, y: scale).translatedBy(x: -center.x, y: -center.y)
    }

    func point(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
        let value = MKMapPoint(coordinate)
        return CGPoint(x: value.x, y: value.y).applying(transform)
    }
}

private struct Coastline: View {
    @Environment(\.vauPalette) private var palette
    let projection: ChartProjection

    // Public domain Natural Earth 1:50m land polygons, clipped to the routes.
    private static let coast: Path = {
        var path = Path()
        guard let url = Bundle.module.url(forResource: "asia-coast", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rings = try? JSONDecoder().decode([[CGPoint]].self, from: data) else { return path }
        for ring in rings {
            path.addLines(ring.map {
                let p = MKMapPoint(CLLocationCoordinate2D(latitude: $0.y, longitude: $0.x))
                return CGPoint(x: p.x, y: p.y)
            })
            path.closeSubpath()
        }
        return path
    }()

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.subtleBlueFill))
            let land = Self.coast.applying(projection.transform)
            context.fill(land, with: .color(palette.isDark ? palette.elevatedSurface : palette.surface))
            context.stroke(land, with: .color(palette.secondaryInk.opacity(0.4)), lineWidth: 0.6)
        }
    }
}

struct FlightTrack: View, Animatable {
    var start: CGPoint
    var end: CGPoint
    var control: CGPoint
    var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    nonisolated static func point(from a: CGPoint, via b: CGPoint, to c: CGPoint, at t: CGFloat) -> CGPoint {
        let s = 1 - t
        return CGPoint(x: s*s*a.x + 2*s*t*b.x + t*t*c.x, y: s*s*a.y + 2*s*t*b.y + t*t*c.y)
    }

    var body: some View {
        let p = Self.point(from: start, via: control, to: end, at: progress)
        let q = CGPoint(x: start.x + (control.x - start.x) * progress,
                        y: start.y + (control.y - start.y) * progress)
        let dx = (control.x - start.x) * (1 - progress) + (end.x - control.x) * progress
        let dy = (control.y - start.y) * (1 - progress) + (end.y - control.y) * progress
        ZStack {
            Path { path in
                path.move(to: start)
                path.addQuadCurve(to: end, control: control)
            }.stroke(style: StrokeStyle(lineWidth: 1.4, dash: [4, 4])).opacity(0.72)
            Path { path in
                path.move(to: start)
                path.addQuadCurve(to: p, control: q)
            }.stroke(lineWidth: 2)
            Circle().frame(width: 8, height: 8).position(start)
            Circle().stroke(lineWidth: 2).frame(width: 9, height: 9).position(end)
            Image(systemName: "airplane")
                .font(.system(size: 29))
                .rotationEffect(.radians(atan2(dy, dx)))
                .shadow(color: .black.opacity(0.45), radius: 4, y: 3)
                .position(p)
        }
    }
}
