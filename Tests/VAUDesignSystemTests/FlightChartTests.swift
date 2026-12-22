import MapKit
import SwiftUI
import Testing
@testable import VAUDesignSystem

@MainActor
@Suite("Flight chart")
struct FlightChartTests {
    @Test(arguments: FlightChart.Route.allCases)
    func cameraFramesBothAirports(_ route: FlightChart.Route) {
        let region = route.region
        let viewport = CGRect(x: 0, y: 0, width: 320, height: 172)
        let offline = ChartProjection(region: region, size: viewport.size)
        for airport in [FlightChart.Route.origin, route.arrival] {
            #expect(viewport.insetBy(dx: 30, dy: 40).contains(offline.point(airport)))
            #expect(abs(region.center.latitude - airport.latitude) < region.span.latitudeDelta / 2)
            #expect(abs(region.center.longitude - airport.longitude) < region.span.longitudeDelta / 2)
        }
    }

    @Test func aircraftFollowsTheCurveAtBothGatesAndMidFlight() {
        let a = CGPoint(x: 16, y: 120)
        let b = CGPoint(x: 80, y: 0)
        let c = CGPoint(x: 144, y: 80)
        #expect(FlightTrack.point(from: a, via: b, to: c, at: 0) == a)
        #expect(FlightTrack.point(from: a, via: b, to: c, at: 0.5) == CGPoint(x: 80, y: 50))
        #expect(FlightTrack.point(from: a, via: b, to: c, at: 1) == c)
    }

    @Test(arguments: [VAUColorTokens.daylight, .obsidian])
    func actionInkIsLegibleOnFilledButtons(_ palette: VAUColorTokens) {
        let ink = palette.isDark ? palette.specs.canvas : VAUSRGB(hex: 0xFFFFFF)
        #expect(palette.signFill == palette.accentBlue)
        #expect(palette.signInk == palette.onAccent)
        #expect(palette.onAccent == (palette.isDark ? palette.canvas : Color.white))
        for fill in [palette.specs.accentBlue, palette.specs.accentCopper, palette.specs.danger] {
            #expect(ink.contrastRatio(against: fill) >= 4.5)
        }
    }
}
