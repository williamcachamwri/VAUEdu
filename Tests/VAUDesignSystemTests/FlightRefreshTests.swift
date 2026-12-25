import SwiftUI
import Testing
@testable import VAUDesignSystem

@MainActor
@Suite("Flight pull to refresh")
struct FlightRefreshTests {
    @Test func overscrollAndShortPullDoNotRefresh() {
        var pull = FlightRefreshState()
        pull.move(to: 150)
        #expect(!pull.armed)
        #expect(pull.startedAt == nil)
        pull.move(to: 0)
        pull.beginDrag()
        pull.endDrag(at: FlightRefreshState.threshold - 1, released: true)
        #expect(pull.startedAt == nil)
        #expect(pull.inset == 0)
    }

    @Test func artworkRequiresAnActiveDeepPull() {
        var pull = FlightRefreshState()
        pull.move(to: FlightRefreshState.threshold)
        #expect(!pull.isVisible)
        pull.move(to: 0)
        pull.beginDrag()
        pull.move(to: FlightRefreshState.revealDistance)
        #expect(!pull.isVisible)
        pull.move(to: FlightRefreshState.revealDistance + 16)
        #expect(pull.isVisible && pull.progress == 0.5)
        pull.move(to: FlightRefreshState.revealDistance - 1)
        #expect(!pull.isVisible)
        pull.endDrag(at: 0, released: true)
        #expect(pull.startedAt == nil)
        pull.start()
        #expect(pull.isVisible && pull.inset == pull.height)
        pull.finish()
        #expect(!pull.isVisible)
    }

    @Test func jitterDoesNotRearmAndPullCanBeRetracted() {
        var pull = FlightRefreshState()
        let threshold = FlightRefreshState.threshold
        pull.beginDrag()
        pull.move(to: threshold)
        #expect(pull.armed)
        pull.move(to: threshold - 2)
        #expect(pull.armed)
        pull.move(to: threshold / 2)
        #expect(!pull.armed)
        pull.endDrag(at: threshold / 2, released: true)
        #expect(pull.startedAt == nil)
    }

    @Test func cancelledGestureDoesNotStartLoading() {
        var pull = FlightRefreshState()
        pull.beginDrag()
        pull.move(to: FlightRefreshState.threshold)
        pull.endDrag(at: FlightRefreshState.threshold, released: false)
        #expect(!pull.armed)
        #expect(pull.startedAt == nil)
    }

    @Test func releaseUsesFinalGeometryAndHoldsSpaceThroughRebound() throws {
        var pull = FlightRefreshState()
        pull.beginDrag()
        pull.move(to: 60)
        pull.endDrag(at: FlightRefreshState.threshold, released: true)
        let start = try #require(pull.startedAt)
        #expect(pull.height == FlightRefreshState.threshold)
        #expect(pull.inset == 0)
        pull.move(to: 40)
        #expect(pull.height == 64)
        pull.move(to: 0)
        #expect(pull.inset == 64)
        #expect(pull.progress == 1)
        pull.beginDrag()
        pull.endDrag(at: 100, released: true)
        pull.start()
        #expect(pull.startedAt == start)
        pull.move(to: 0)
        pull.finish()
        #expect(pull.height == 0)
        #expect(pull.startedAt == nil)
    }

    @Test func extraTravelIsReversibleAndReleaseRetainsTheFlightPath() {
        var pull = FlightRefreshState()
        pull.beginDrag()
        pull.move(to: FlightRefreshState.threshold)
        #expect(pull.depth == 0)
        #expect(pull.circuitBeganAt == nil)
        pull.move(to: FlightRefreshState.circuitDistance)
        #expect(pull.completedCircuit)
        let start = pull.circuitBeganAt
        pull.move(to: FlightRefreshState.circuitDistance - 3)
        #expect(pull.completedCircuit)
        pull.move(to: 168)
        #expect(pull.depth == 0.5)
        #expect(pull.circuitBeganAt == start)
        #expect(!pull.completedCircuit)
        pull.move(to: FlightRefreshState.threshold)
        #expect(pull.depth == 0)
        #expect(pull.circuitBeganAt == nil)
        pull.endDrag(at: 168, released: true)
        pull.move(to: 0)
        #expect(pull.depth == 0.5)
        #expect(pull.followsCircuit)
        #expect(pull.height == 104)
        pull.finish()
        #expect(pull.depth == 0)
        #expect(pull.circuitBeganAt == nil)
    }

    @Test func aircraftStaysInTheHeaderDuringDragAndLaunch() {
        let tip = CGPoint(x: 24, y: -48.0 * 439 / 1042)
        for distance in stride(from: CGFloat(88), through: 352, by: 2) {
            var pull = FlightRefreshState()
            pull.beginDrag()
            pull.move(to: distance)
            let held = RefreshFlightPath(size: CGSize(width: 320, height: distance),
                                         tip: tip, progress: 1, pull: pull, reduceMotion: false)
            let first = held.pose(at: 0, exit: 0)
            pull.endDrag(at: distance, released: true)
            for frame in 0...60 {
                let elapsed = Double(frame) / 60
                pull.move(to: distance * exp(-elapsed * 13))
                let size = CGSize(width: 320, height: pull.height)
                let route = RefreshFlightPath(size: size, tip: tip, progress: 1, pull: pull, reduceMotion: false)
                let jet = route.pose(at: elapsed, exit: 0)
                if frame == 0 {
                    #expect(jet.x == first.x && jet.y == first.y)
                }
                let transform = CGAffineTransform(translationX: size.width / 2 + jet.x,
                                                  y: size.height / 2 + 12 + jet.y).rotated(by: jet.angle)
                let rect = jet.imageRect.applying(transform)
                if !CGRect(origin: .zero, size: size).contains(rect) {
                    Issue.record("Clipped at pull \(distance), frame \(frame): \(rect), size \(size)")
                    return
                }
            }
        }
    }
}
