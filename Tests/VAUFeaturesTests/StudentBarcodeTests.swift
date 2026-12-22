import Testing
@testable import VAUFeatures

@Suite("Printed student number")
struct StudentBarcodeTests {
    @Test func numericStubHasQuietZonesAndCorrectChecksum() throws {
        let pattern = try #require(StudentBarcodePattern("1234567890"))
        #expect(pattern.checksum == 85)
        #expect(pattern.width == 114)
        #expect(pattern.bars.first == 12..<14)
        #expect(pattern.bars.last == 100..<102)
        #expect(StudentBarcodePattern("AB123") == nil)
        #expect(StudentBarcodePattern("123") == nil)
        #expect(StudentBarcodePattern("") == nil)
    }

    @Test func allDigitPairsUseElevenModules() {
        for i in 0...99 {
            let pair = i < 10 ? "0\(i)" : String(i)
            #expect(StudentBarcodePattern(pair)?.width == 70)
        }
    }
}
