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

    @Test func cachedTrackPreservesEveryOriginalSample() {
        #expect(Flight.track.count == 73)
        for (index, sample) in Flight.track.enumerated() {
            let time = Double(index) / 72
            #expect(sample.time == time)
            let expected = Flight.point(at: time)
            #expect(sample.point.x == expected.x && sample.point.y == expected.y)
        }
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
        CGSize(width: 288, height: 156), CGSize(width: 358, height: 231),
        CGSize(width: 398, height: 285), CGSize(width: 452, height: 156),
        CGSize(width: 452, height: 285)
    ])
    func overviewFitsInsideTicketAboveAttribution(_ size: CGSize) {
        let rect = Flight.framing(size: size, approaching: false)
        for index in 0...100 {
            let p = Flight.point(at: Double(index) / 100)
            let x = size.width * (p.x - rect.minX) / rect.width
            let y = size.height * (p.y - rect.minY) / rect.height
            #expect(x >= 34 && x <= size.width - 34)
            #expect(y >= 22 && y <= size.height - 44)
        }
        let close = Flight.framing(size: size, approaching: true)
        #expect(close.width < rect.width)
        #expect(abs(close.midX - Flight.campus.x) < 0.01)
        #expect(close.contains(Flight.campus))
    }
}
