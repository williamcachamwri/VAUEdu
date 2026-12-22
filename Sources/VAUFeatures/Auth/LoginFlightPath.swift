import MapKit
import VAUMapEngine

/// North-up, flat map. Work in projected coordinates so the first leg
/// stays on the runway at every zoom. The turn is illustrative.
nonisolated struct LoginFlightPath {
    // VVTS 07R displaced threshold and opposite end of the same centerline.
    static let threshold = MKMapPoint(CLLocationCoordinate2D(latitude: 10.813889, longitude: 106.643333))
    static let runwayEnd = MKMapPoint(CLLocationCoordinate2D(latitude: 10.823611, longitude: 106.669444))
    static let campus = MKMapPoint(CLLocationCoordinate2D(
        latitude: Campus1Catalog.latitude, longitude: Campus1Catalog.longitude
    ))

    static let rotation = 0.32
    static let ready = 0.32

    // The chart and the solid trail share precisely the same subdivision.
    static let track = (0...72).map { index in
        let t = Double(index) / 72
        return (time: t, point: point(at: t))
    }

    static func point(at progress: Double) -> MKMapPoint {
        let t = min(1, max(0, progress))
        let a = threshold
        let dx = runwayEnd.x - a.x
        let dy = runwayEnd.y - a.y
        // Rotate near midfield. Match velocity on both sides of the join.
        let roll = 0.47
        let amount = roll * min(1, t / rotation)
        let lift = MKMapPoint(x: a.x + dx * amount, y: a.y + dy * amount)
        guard t > rotation else { return lift }
        let lead = roll * (1 - rotation) / (3 * rotation)
        let b = MKMapPoint(x: lift.x + dx * lead, y: lift.y + dy * lead)
        let c = MKMapPoint(x: campus.x - dx * 0.17, y: lift.y + dy * 0.12)
        let u = (t - rotation) / (1 - rotation)
        let v = 1 - u
        func cubic(_ p: Double, _ q: Double, _ r: Double, _ s: Double) -> Double {
            v*v*v*p + 3*v*v*u*q + 3*v*u*u*r + u*u*u*s
        }
        return MKMapPoint(x: cubic(lift.x, b.x, c.x, campus.x), y: cubic(lift.y, b.y, c.y, campus.y))
    }

    /// Fit the printed chart inside the pass, above the Apple Maps credit.
    /// The destination shot follows the turn and settles above the ticket.
    static func framing(size: CGSize, approaching: Bool) -> MKMapRect {
        let width = max(1, size.width)
        let height = max(1, size.height)
        let top = 8.0
        let bottom = 30.0
        let north = point(at: 0.50).y
        let scale = max((campus.x - threshold.x) / max(1, width * 0.67),
                        (campus.y - north) / max(1, height - top - bottom - 36))
        let zoom = approaching ? 2.1 : 1
        let units = scale / zoom
        let x = approaching ? campus.x : (threshold.x + campus.x) / 2
        let y = approaching ? campus.y : (north + campus.y) / 2
        return MKMapRect(x: x - units * width / 2, y: y - units * (height + top - bottom) / 2,
                         width: width * units, height: height * units)
    }
}
