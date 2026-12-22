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

    @Test(arguments: [CGFloat(288), 358, 452])
    func loginRequiresTravelOrIntentionalFlickFromEitherSide(width: CGFloat) {
        for direction: CGFloat in [-1, 1] {
            func pull(_ fraction: CGFloat) -> CGFloat {
                LoginPull.progress(x: fraction * width * direction, width: width)
            }
            #expect(!TicketPull.releases(pull(0.12), predicted: pull(0.85)))
            #expect(!TicketPull.releases(pull(0.32), predicted: pull(-0.9)))
            #expect(!TicketPull.releases(pull(0.35), predicted: pull(0.35)))
            #expect(TicketPull.releases(pull(0.32), predicted: pull(0.8)))
            #expect(TicketPull.releases(pull(0.54), predicted: pull(0.54)))
            #expect(pull(2) == direction)
        }
    }

    @Test func unmeasuredLoginTicketCannotRelease() {
        #expect(LoginPull.progress(x: 240, width: 0) == 0)
        #expect(LoginPull.progress(x: .nan, width: 320) == 0)
    }

    @Test func rejectsTapsAndReversals() {
        #expect(!TicketPull.releases(0.15, predicted: 1))
        #expect(!TicketPull.releases(0.5, predicted: -1))
        #expect(TicketPull.releases(-0.5, predicted: -1))
        #expect(TicketPull.releases(0.8, predicted: 0.8))
    }

    @Test func scrollingAndPullToRefreshWinOnBothStudentStubs() {
        for zone in [StudentTearZone.qr, .barcode(width: 354)] {
            for dy: CGFloat in [-62, 62] {
                #expect(!zone.starts(.init(width: 0, height: dy)))
                #expect(!zone.starts(.init(width: -16, height: dy)))
                #expect(!zone.starts(.init(width: 16, height: dy)))
                #expect(!zone.starts(.init(width: dy, height: dy)))
            }
            #expect(!zone.starts(.zero))
            #expect(!zone.starts(.init(width: -CGFloat.infinity, height: 0)))
            #expect(!zone.starts(.init(width: -100, height: CGFloat.nan)))
        }
        #expect(!StudentTearZone.barcode(width: 0).starts(.init(width: 20, height: 0)))
    }

    @Test func homeTearStaysLockedToTheInwardPull() {
        let zone = StudentTearZone.qr
        #expect(zone.starts(.init(width: -18, height: 7)))
        #expect(!zone.starts(.init(width: 18, height: 7)))
        let value = zone.progress(.init(width: -44, height: 91), fromLeft: false)
        #expect(value == 0.5)
        #expect(!TicketPull.releases(value, predicted: 0))
        #expect(TicketPull.releases(value, predicted: 1))
        #expect(zone.progress(.init(width: 30, height: 0), fromLeft: false) == 0)
    }

    @Test(arguments: [CGFloat(-1), 1])
    func fullPassKeepsTheInitialNotchUntilRelease(sign: CGFloat) {
        let zone = StudentTearZone.barcode(width: 350)
        #expect(zone.starts(.init(width: 16 * sign, height: 8)))
        let half = zone.progress(.init(width: 100 * sign, height: 10), fromLeft: sign > 0)
        let full = zone.progress(.init(width: 210 * sign, height: 10), fromLeft: sign > 0)
        let reversed = zone.progress(.init(width: -180 * sign, height: 0), fromLeft: sign > 0)
        #expect(half.sign == sign.sign)
        #expect(full.sign == sign.sign)
        #expect(reversed == 0)
        #expect(!TicketPull.releases(half, predicted: reversed))
        #expect(TicketPull.releases(full, predicted: full))
        #expect(!TicketPull.releases(0, predicted: 0))
    }

    @Test func homeStubIgnoresScrollingAndOutwardSwipes() {
        #expect(!StubPull.startsTear(.init(width: -30, height: 90)))
        #expect(!StubPull.startsTear(.init(width: -70, height: -90)))
        #expect(!StubPull.startsTear(.init(width: 80, height: 0)))
        #expect(!StubPull.startsTear(.init(width: -CGFloat.infinity, height: 0)))
        #expect(!StubPull.startsTear(.init(width: -12, height: 10)))
        #expect(StubPull.startsTear(.init(width: -14, height: -10)))
        #expect(StubPull.startsTear(.init(width: -14, height: 10)))
    }

    @Test func acceptedTearTracksOnlyHorizontalDisplacement() {
        #expect(StubPull.progress(x: -44) == 0.5)
        #expect(StubPull.progress(x: -400) == 1)
        #expect(StubPull.progress(x: 10) == 0)
        #expect(StubPull.progress(x: -.infinity) == 0)
    }

    @Test func homeStubNeedsAnIntentionalPullOrFlick() {
        func pull(_ x: CGFloat) -> CGFloat { StubPull.progress(x: x) }
        #expect(!TicketPull.releases(pull(-15), predicted: pull(-120)))
        #expect(!TicketPull.releases(pull(-40), predicted: pull(10)))
        #expect(TicketPull.releases(pull(-40), predicted: pull(-120)))
        #expect(TicketPull.releases(pull(-70), predicted: pull(-72)))
    }

    @Test func extractsShortClassCodeForCompactBoardingPassStub() {
        #expect(PassPrint.shortClassCode(from: "26IT202 - Công nghệ thông tin") == "26IT202")
        #expect(PassPrint.shortClassCode(from: "26IT202 (Chính quy)") == "26IT202")
        #expect(PassPrint.shortClassCode(from: "26IT202") == "26IT202")
        #expect(PassPrint.shortClassCode(from: "--") == nil)
        #expect(PassPrint.shortClassCode(from: "   ") == nil)
    }
}
