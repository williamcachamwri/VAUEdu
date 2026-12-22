import Foundation
import Testing
import VAUNetworking

@Suite("BFFEnvelopeDecoder")
struct BFFEnvelopeDecoderTests {
    private struct GradeSample: Decodable, Equatable {
        let gpa4: FlexibleDouble
        let credits: FlexibleInt
        let passed: FlexibleBool
        let examDate: FlexibleDate
    }

    @Test func unwrapsStandardEnvelopeResultPayloadAndBareRoot() throws {
        let standard = Data(#"{"statusCode":200,"success":true,"message":"OK","data":{"gpa4":"3.45","credits":"15","passed":"true","examDate":"2026-12-22T08:30:00.250+07:00"}}"#.utf8)
        let resultWrapped = Data(#"{"result":{"gpa4":"3,45","credits":15,"passed":1,"examDate":"22/12/2026 08:30"}}"#.utf8)
        let payloadWrapped = Data(#"{"payload":{"gpa4":3.45,"credits":"15.0","passed":true,"examDate":"2026-12-22"}}"#.utf8)
        let bareRoot = Data(#"{"gpa4":"3.45","credits":15,"passed":"yes","examDate":"22/12/2026"}"#.utf8)

        let decodedStandard = try BFFEnvelopeDecoder.decode(GradeSample.self, from: standard)
        let decodedResult = try BFFEnvelopeDecoder.decode(GradeSample.self, from: resultWrapped)
        let decodedPayload = try BFFEnvelopeDecoder.decode(GradeSample.self, from: payloadWrapped)
        let decodedBare = try BFFEnvelopeDecoder.decode(GradeSample.self, from: bareRoot)

        #expect(decodedStandard.gpa4.value == 3.45)
        #expect(decodedResult.gpa4.value == 3.45)
        #expect(decodedPayload.gpa4.value == 3.45)
        #expect(decodedBare.gpa4.value == 3.45)

        #expect(decodedStandard.credits.value == 15)
        #expect(decodedPayload.credits.value == 15)
        #expect(decodedBare.passed.value == true)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        #expect(calendar.component(.year, from: decodedBare.examDate.value) == 2026)
        #expect(calendar.component(.month, from: decodedBare.examDate.value) == 12)
        #expect(calendar.component(.day, from: decodedBare.examDate.value) == 22)
        #expect(calendar.component(.hour, from: decodedResult.examDate.value) == 8)
        #expect(calendar.component(.minute, from: decodedResult.examDate.value) == 30)
    }

    @Test func throwsServerRejectedWhenEnvelopeSuccessIsFalse() {
        let rejected = Data(#"{"statusCode":400,"success":false,"message":"Qua han gia han hoc phi","data":null}"#.utf8)
        #expect(throws: BFFDecodeError.serverRejected(statusCode: 400, message: "Qua han gia han hoc phi")) {
            _ = try BFFEnvelopeDecoder.decode(GradeSample.self, from: rejected)
        }
    }

    @Test func rejectsCorruptDecimalStringInsteadOfZeroing() {
        let corrupt = Data(#"{"gpa4":"not-a-number","credits":15,"passed":true,"examDate":"2026-12-22"}"#.utf8)
        #expect(throws: BFFDecodeError.self) {
            _ = try BFFEnvelopeDecoder.decode(GradeSample.self, from: corrupt)
        }
    }

    @Test func preservesNumericZeroAndOneDistinctFromBooleans() throws {
        let numericEdge = Data(#"{"statusCode":200,"success":true,"data":{"gpa4":1,"credits":0,"passed":false,"examDate":"2026-12-22"}}"#.utf8)
        let decoded = try BFFEnvelopeDecoder.decode(GradeSample.self, from: numericEdge)
        #expect(decoded.gpa4.value == 1.0)
        #expect(decoded.credits.value == 0)
        #expect(decoded.passed.value == false)
    }
}
