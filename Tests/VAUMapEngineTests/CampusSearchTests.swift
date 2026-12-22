import Testing
@testable import VAUMapEngine

@Suite("Campus Search & Room Focus Resolution")
struct CampusSearchTests {
    @Test func diacriticInsensitiveCrossCampusSearchFindsRoomsByNameKeywordAndService() {
        let daoTao = CampusSearchEngine.search("dao tao", activeCampus: .cs2)
        #expect(daoTao.first?.id == "A303")
        #expect(daoTao.first?.campus == .cs1)

        let hocPhi = CampusSearchEngine.search("hoc phi", activeCampus: .cs2)
        #expect(hocPhi.contains { $0.id == "A018" })

        let cntt = CampusSearchEngine.search("cntt", activeCampus: .cs1)
        #expect(cntt.contains { $0.id == "G506" && $0.campus == .cs2 })

        let thuVien = CampusSearchEngine.search("thu vien", activeCampus: .cs1)
        #expect(thuVien.contains { $0.id == "TV" && $0.campus == .cs2 })

        let hoiTruong = CampusSearchEngine.search("hoi truong", activeCampus: .cs1)
        #expect(hoiTruong.contains { $0.id == "F100" && $0.campus == .cs2 })

        let khaiThac = CampusSearchEngine.search("khai thac", activeCampus: .cs2)
        #expect(khaiThac.contains { $0.id == "D13" && $0.campus == .cs1 })
    }

    @Test func emptySearchScopesToActiveCampusAndRespectsCategoryFilters() {
        let cs1Browse = CampusSearchEngine.search("", activeCampus: .cs1)
        #expect(!cs1Browse.isEmpty)
        #expect(cs1Browse.allSatisfy { $0.campus == .cs1 })

        let cs2Browse = CampusSearchEngine.search("", activeCampus: .cs2)
        #expect(!cs2Browse.isEmpty)
        #expect(cs2Browse.allSatisfy { $0.campus == .cs2 })

        let labsOnly = CampusSearchEngine.search(
            "",
            activeCampus: .cs1,
            categories: [.lab],
            includeBuildings: false
        )
        #expect(labsOnly.count == 5)
        #expect(labsOnly.allSatisfy { $0.category == .lab })
    }

    @Test(arguments: [
        ("F100", "F100", "toaH", CampusID.cs2, 0, Optional("16"), false),
        ("Hội trường F100", "F100", "toaH", CampusID.cs2, 0, Optional("16"), false),
        ("Phòng thi G506", "G506", "toaG", CampusID.cs2, 5, nil, false),
        ("P. A303", "A303", "toaA", CampusID.cs1, 3, Optional("02"), false),
        ("A.201", "A201", "toaA", CampusID.cs1, 2, Optional("02"), false),
        ("D14", "D13", "toaD", CampusID.cs1, 1, Optional("07"), false),
        ("E01", "E01", "toaE", CampusID.cs1, 1, Optional("10"), false),
        ("B005", "B005", "toaB", CampusID.cs1, 0, Optional("08"), true),
        ("K401", "K401", "toaK", CampusID.cs2, 4, nil, true),
    ])
    func resolveRoomHandlesCatalogedOverridesAndDynamicSynthesis(
        raw: String,
        expectedID: String,
        expectedBuildingID: String,
        expectedCampus: CampusID,
        expectedFloor: Int,
        expectedStairID: String?,
        expectedSynthesized: Bool
    ) throws {
        let room = try #require(CampusSearchEngine.resolveRoom(raw))
        #expect(room.id == expectedID)
        #expect(room.buildingID == expectedBuildingID)
        #expect(room.campus == expectedCampus)
        #expect(room.floor == expectedFloor)
        #expect(room.stairID == expectedStairID)
        #expect(room.isSynthesized == expectedSynthesized)
    }

    @Test(arguments: ["Z999", "", "   ", "C999", "G901", "???"])
    func resolveRoomRejectsUnknownBuildingsAndOutOfRangeFloors(raw: String) {
        #expect(CampusSearchEngine.resolveRoom(raw) == nil)
    }

    @Test func searchQuerySynthesizesValidUncatalogedRoomInline() {
        let results = CampusSearchEngine.search("B205", activeCampus: .cs2)
        #expect(results.first?.id == "B205")
        #expect(results.first?.campus == .cs1)
    }
}
