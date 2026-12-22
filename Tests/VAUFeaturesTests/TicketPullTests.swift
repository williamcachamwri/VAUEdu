import Foundation
import Testing
@testable import VAUFeatures

@Suite("Ticket perforation")
struct TicketPullTests {
    @Test func bothEdgesTravelTheSameDistance() {
        let left = TicketPull.distance(.init(width: 100, height: 40), width: 300, startsOnLeft: true)
        let right = TicketPull.distance(.init(width: -100, height: 40), width: 300, startsOnLeft: false)
        #expect(left == -right)
        #expect(left > 0 && left < 1)
        #expect(TicketPull.distance(.init(width: 1_000, height: 0), width: 300, startsOnLeft: true) == 1)
        #expect(TicketPull.distance(.zero, width: 0, startsOnLeft: true) == 0)
    }

    @Test func rejectsTapsAndReversals() {
        #expect(!TicketPull.releases(0.15, predicted: 1))
        #expect(!TicketPull.releases(0.5, predicted: -1))
        #expect(TicketPull.releases(-0.5, predicted: -1))
        #expect(TicketPull.releases(0.8, predicted: 0.8))
    }

    @Test func extractsShortClassCodeForCompactBoardingPassStub() {
        #expect(PassPrint.shortClassCode(from: "26IT202 - Công nghệ thông tin") == "26IT202")
        #expect(PassPrint.shortClassCode(from: "26IT202 (Chính quy)") == "26IT202")
        #expect(PassPrint.shortClassCode(from: "26IT202") == "26IT202")
        #expect(PassPrint.shortClassCode(from: "--") == nil)
        #expect(PassPrint.shortClassCode(from: "   ") == nil)
    }
}
