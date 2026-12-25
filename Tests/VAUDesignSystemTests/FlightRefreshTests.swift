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
        pull.move(to: 120)
        pull.endDrag(at: 120, released: false)
        #expect(!pull.armed)
        #expect(pull.startedAt == nil)
    }

    @Test func releaseUsesFinalGeometryAndHoldsSpaceThroughRebound() throws {
        var pull = FlightRefreshState()
        pull.beginDrag()
        pull.move(to: 60)
        pull.endDrag(at: 92, released: true)
        let start = try #require(pull.startedAt)
        #expect(pull.height == 92)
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
}
