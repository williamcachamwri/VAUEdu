import MapKit
import Testing
import VAUMapEngine
@testable import VAUFeatures

@Suite("SGN to VAU login flight")
struct LoginFlightPathTests {
    typealias Flight = LoginFlightPath

    @Test func takesOffAlongTheRunwayAndArrivesAtCampusOne() {
        let start = Flight.point(at: -1)
        let ready = Flight.point(at: Flight.ready)
        let arrival = Flight.point(at: 2)
        #expect(start.distance(to: Flight.threshold) < 0.01)
        #expect(abs(start.distance(to: ready) + ready.distance(to: Flight.runwayEnd)
                    - start.distance(to: Flight.runwayEnd)) < 0.01)
        #expect(abs(arrival.coordinate.latitude - Campus1Catalog.latitude) < 0.000001)
        #expect(abs(arrival.coordinate.longitude - Campus1Catalog.longitude) < 0.000001)
    }

    @Test func turnDoesNotSnapOrChangeSpeedAtLiftoff() {
        let t = Flight.rotation
        let before = Flight.point(at: t - 0.0001)
        let at = Flight.point(at: t)
        let after = Flight.point(at: t + 0.0001)
        #expect(abs((after.x - at.x) - (at.x - before.x)) < 0.001)
        #expect(abs((after.y - at.y) - (at.y - before.y)) < 0.001)
    }

    @Test(arguments: [
        CGSize(width: 320, height: 232), CGSize(width: 390, height: 357),
        CGSize(width: 430, height: 430), CGSize(width: 844, height: 212),
        CGSize(width: 1024, height: 392)
    ])
    func overviewKeepsBothSignsAndRouteClearOfControls(_ size: CGSize) {
        let inset = min(62, size.height - 212)
        let rect = Flight.framing(size: size, topInset: inset, approaching: false)
        for index in 0...100 {
            let p = Flight.point(at: Double(index) / 100)
            let x = size.width * (p.x - rect.minX) / rect.width
            let y = size.height * (p.y - rect.minY) / rect.height
            #expect(x >= 34 && x <= size.width - 34)
            #expect(y >= inset + 65 && y <= size.height - 51)
        }
        let close = Flight.framing(size: size, topInset: inset, approaching: true)
        #expect(close.width < rect.width)
        #expect(abs(close.midX - Flight.campus.x) < 0.01)
        #expect(close.contains(Flight.campus))
    }
}
