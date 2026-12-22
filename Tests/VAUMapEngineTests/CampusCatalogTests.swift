import Foundation
import Testing
@testable import VAUMapEngine

@Suite("Campus Catalog & Geometry")
struct CampusCatalogTests {
    @Test func campusCatalogContainsExactEntityCounts() {
        #expect(CampusCatalog.allCampuses.count == 2)
        #expect(CampusCatalog.buildings(in: .cs1).count == 5)
        #expect(CampusCatalog.buildings(in: .cs2).count == 6)
        #expect(CampusCatalog.allBuildings.count == 11)

        let totalSkybridges = CampusCatalog.allBuildings.reduce(0) { $0 + $1.skybridges.count }
        #expect(totalSkybridges == 4)

        #expect(CampusCatalog.stairs(in: .cs1).count == 9)
        #expect(CampusCatalog.stairs(in: .cs2).count == 8)
        #expect(CampusCatalog.allStairs.count == 17)

        #expect(CampusCatalog.gates(in: .cs1).count == 2)
        #expect(CampusCatalog.gates(in: .cs2).count == 1)
        #expect(CampusCatalog.allGates.count == 3)

        #expect(CampusCatalog.allTrees.count == 13)
        #expect(CampusCatalog.wcs(in: .cs1).count == 8)
        #expect(CampusCatalog.wcs(in: .cs2).count == 5)
        #expect(CampusCatalog.allWCs.count == 13)

        // 24 rooms from bando.html plus explicit F100 auditorium entry.
        #expect(CampusCatalog.allRooms.count == 25)
    }

    @Test func allSeventeenStaircasesHaveValid3DShaftSpecsIncludingRadar17And18() throws {
        let expectedCodes = (2...18).map { String(format: "%02d", $0) }
        let actualCodes = CampusCatalog.allStairs.map(\.code)
        #expect(actualCodes == expectedCodes)

        for stair in CampusCatalog.allStairs {
            #expect(stair.id == "st\(stair.code)")
            #expect(stair.shaft.width > 0)
            #expect(stair.shaft.depth > 0)
            #expect(stair.shaft.servedFloors > 0)
            #expect(stair.shaft.flightCount > 0)
            #expect(stair.shaft.topElevation > stair.shaft.baseElevation)
            #expect(CampusCatalog.building(id: stair.buildingID) != nil)
        }

        let stair17 = try #require(CampusCatalog.stair(code: "17"))
        #expect(stair17.buildingID == "radar1")
        #expect(stair17.position == MapPoint2D(x: 271.0, y: 951.5))
        #expect(stair17.shaft.hasOutdoorCanopy)
        #expect(abs(stair17.shaft.topElevation - 42.2) < 1e-6)

        let stair18 = try #require(CampusCatalog.stair(code: "18"))
        #expect(stair18.buildingID == "radar2")
        #expect(stair18.position == MapPoint2D(x: 678.0, y: 951.5))
        #expect(stair18.shaft.hasOutdoorCanopy)
        #expect(abs(stair18.shaft.topElevation - 42.2) < 1e-6)
    }

    @Test func catalogRoomsPreserveOfficeHoursServicesAndF100Fix() throws {
        let roomsWithHours = CampusCatalog.allRooms.filter { $0.officeHours != nil }
        #expect(Set(roomsWithHours.map(\.id)) == Set(["A303", "A018", "A014", "A015"]))

        let a303 = try #require(CampusCatalog.room(id: "A303"))
        #expect(a303.floor == 3)
        #expect(a303.stairID == "02")
        #expect(a303.services.count == 6)

        let a014 = try #require(CampusCatalog.room(id: "A014"))
        #expect(a014.floor == 0)
        #expect(a014.services.count == 3)

        let e01 = try #require(CampusCatalog.room(id: "E01"))
        #expect(e01.floor == 1)
        #expect(e01.stairID == "10")

        let d13 = try #require(CampusCatalog.room(id: "D13"))
        #expect(d13.alternateCodes == ["D13", "D14"])

        let f100 = try #require(CampusCatalog.room(id: "F100"))
        #expect(f100.campus == .cs2)
        #expect(f100.buildingID == "toaH")
        #expect(f100.floor == 0)
        #expect(f100.stairID == "16")
        #expect(f100.position == MapPoint2D(x: 538.0, y: 1124.0))
    }

    @Test func viewBoxTransforms2DPointsToCentered3DWorldCoordinates() {
        let cs1Box = CampusCatalog.campus(.cs1).viewBox
        #expect(cs1Box.originX == 685.0)
        #expect(cs1Box.originZ == 380.0)
        let cs1World = cs1Box.worldPosition(for: MapPoint2D(x: 715.0, y: 447.5), elevation: 1.2)
        #expect(cs1World == MapPoint3D(x: 30.0, y: 1.2, z: 67.5))

        let cs2Box = CampusCatalog.campus(.cs2).viewBox
        #expect(cs2Box.originX == 482.5)
        #expect(cs2Box.originZ == 990.0)
        let cs2World = cs2Box.worldPosition(for: MapPoint2D(x: 381.0, y: 1125.0), elevation: 0.0)
        #expect(cs2World == MapPoint3D(x: -101.5, y: 0.0, z: 135.0))
    }

    @Test func buildingPolygonsContainRestroomsIndoorStairsAndAutoColumns() throws {
        for wc in CampusCatalog.allWCs {
            let buildingID = try #require(wc.buildingID)
            let building = try #require(CampusCatalog.building(id: buildingID))
            #expect(building.contains(wc.position))
        }

        for stair in CampusCatalog.allStairs where stair.shaft.isIndoor {
            let building = try #require(CampusCatalog.building(id: stair.buildingID))
            #expect(building.contains(stair.position))
        }

        let toaA = try #require(CampusCatalog.building(id: "toaA"))
        let autoColumns = toaA.blocks[1].autoGeneratedColumnPositions()
        #expect(!autoColumns.isEmpty)
        for col in autoColumns {
            #expect(toaA.blocks[1].contains(col))
        }

        let toaC = try #require(CampusCatalog.building(id: "toaC"))
        let arch = try #require(toaC.skybridges.first?.barrelArch)
        #expect(arch.spanWidth > 18.0)
        #expect(arch.depth > 60.0)
        #expect(arch.yawRadians.isFinite)
    }

    @Test func appleMapsURLsIncludeWalkingDirectionsAndCoordinates() throws {
        for campusID in CampusID.allCases {
            let url = CampusCatalog.appleMapsURL(for: campusID)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(components.scheme == "https")
            #expect(components.host == "maps.apple.com")
            let queryItems = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            #expect(queryItems["dirflg"] == "w")
            #expect(!(queryItems["daddr"] ?? "").isEmpty)
            #expect((queryItems["ll"] ?? "").contains(","))
        }

        for gate in CampusCatalog.allGates {
            let url = CampusCatalog.appleMapsURL(for: gate)
            #expect(url.absoluteString.contains("maps.apple.com"))
            #expect(url.absoluteString.contains("dirflg=w"))
        }
    }
}
