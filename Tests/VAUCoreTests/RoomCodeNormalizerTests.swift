import Testing
import VAUCore

@Suite("RoomCodeNormalizer")
struct RoomCodeNormalizerTests {
    @Test func mapsF100ExplicitlyToBuildingHGroundFloor() throws {
        let inputs = ["F100", "f100", "Phòng thi F100", "Hội trường F100", "Phòng - F.100"]

        for input in inputs {
            let normalized = try #require(RoomCodeNormalizer.normalize(input))
            #expect(normalized.canonicalCode == "F100")
            #expect(normalized.buildingLetter == "H")
            #expect(normalized.buildingID == "toaH")
            #expect(normalized.floorIndex == 0)
            #expect(normalized.isExplicitOverride)
        }
    }

    @Test func mapsE01ExplicitlyToFloorOneOfBuildingE() throws {
        let normalized = try #require(RoomCodeNormalizer.normalize("Phòng máy E01"))

        #expect(normalized.canonicalCode == "E01")
        #expect(normalized.buildingLetter == "E")
        #expect(normalized.buildingID == "toaE")
        #expect(normalized.floorIndex == 1)
        #expect(normalized.isExplicitOverride)
    }

    @Test(arguments: [
        ("A303", "A303", "A", "toaA", 3),
        ("P. A303", "A303", "A", "toaA", 3),
        ("Phòng thi G506", "G506", "G", "toaG", 5),
        ("Phòng - A.201", "A201", "A", "toaA", 2),
        ("Room D13", "D13", "D", "toaD", 1),
        ("G_001", "G001", "G", "toaG", 0),
        ("B205A", "B205A", "B", "toaB", 2),
    ])
    func normalizesStandardCampusRoomCodes(
        raw: String,
        expectedCode: String,
        expectedLetter: String,
        expectedBuildingID: String,
        expectedFloor: Int
    ) throws {
        let normalized = try #require(RoomCodeNormalizer.normalize(raw))

        #expect(normalized.canonicalCode == expectedCode)
        #expect(normalized.buildingLetter == expectedLetter)
        #expect(normalized.buildingID == expectedBuildingID)
        #expect(normalized.floorIndex == expectedFloor)
        #expect(!normalized.isExplicitOverride)
    }

    @Test func rejectsBlankAndPunctuationOnlyInputs() {
        #expect(RoomCodeNormalizer.normalize("") == nil)
        #expect(RoomCodeNormalizer.normalize("   \n\t ") == nil)
        #expect(RoomCodeNormalizer.normalize("--") == nil)
        #expect(RoomCodeNormalizer.normalize("Phòng - ") == nil)
    }

    @Test func foldsVietnameseDStrokeAndDiacritics() {
        #expect(RoomCodeNormalizer.foldVietnameseDiacritics("Phòng Đào tạo ĐH") == "Phong Dao tao DH")
        #expect(RoomCodeNormalizer.foldVietnameseDiacritics("đường Nguyễn Văn Trỗi") == "duong Nguyen Van Troi")
    }
}
