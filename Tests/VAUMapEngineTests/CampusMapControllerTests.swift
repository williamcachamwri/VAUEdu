import Foundation
import Testing
@testable import VAUMapEngine

@Suite("CampusMapController State & Floor Peel-Away")
@MainActor
struct CampusMapControllerTests {
    @Test func floorPinsFollowCutawaysAndCampusChanges() {
        let controller = CampusMapController()
        #expect(controller.floorPlanRooms.isEmpty)
        _ = controller.focusRoom("A303")
        #expect(controller.floorPlanRooms.contains { $0.code == "A303" })
        controller.setManualFloor(1)
        #expect(controller.floorPlanRooms.contains { $0.code == "A101" })
        #expect(controller.floorPlanRooms.allSatisfy { $0.floor == 1 && $0.position != nil && !$0.isSynthesized })
        _ = controller.focusRoom("F100")
        #expect(controller.floorPlanRooms.contains { $0.code == "F100" })
        #expect(controller.floorPlanRooms.allSatisfy { $0.campus == .cs2 })
        controller.clearSelection()
        #expect(controller.floorPlanRooms.isEmpty)
    }

    @Test func initialStateDefaultsToCS1ThreeDAndDefaultGates() {
        let controller = CampusMapController()
        #expect(controller.selectedCampus == .cs1)
        #expect(controller.renderMode == .threeD)
        #expect(controller.selection == nil)
        #expect(controller.manualFloorLevel == nil)
        #expect(controller.activeRoute == nil)
        #expect(controller.currentOriginGateID == "cong-nvt")
        #expect(controller.originGateByCampus[.cs2] == "cong-ch")
        #expect(controller.categoryFilters == Set(MapCategory.allCases))
    }

    @Test func focusRoomF100SwitchesToCS2HighlightsAuditoriumAndRoutesViaStair16() throws {
        let controller = CampusMapController(initialCampus: .cs1)
        let result = controller.focusRoom("F100")

        guard case let .focused(room, building, route) = result else {
            Issue.record("Expected F100 to focus successfully")
            return
        }

        #expect(room.id == "F100")
        #expect(building.id == "toaH")
        #expect(controller.selectedCampus == .cs2)
        #expect(controller.highlightedStairID == "16")

        let unwrappedRoute = try #require(route)
        #expect(unwrappedRoute.originGateID == "cong-ch")
        #expect(unwrappedRoute.targetStairID == "16")
        #expect(unwrappedRoute.points2D.last == MapPoint2D(x: 538.0, y: 1124.0))

        let visibility = controller.visibleFloors(for: building)
        #expect(visibility.isCutawayActive)
        #expect(visibility.highlightedFloor == 0)
        #expect(visibility.visibleFloors == [0])
        #expect(visibility.hiddenFloors == [1])
        #expect(visibility.auditoriumOpacity == 1.0)
        #expect(visibility.highlightedBlockIndices.contains(0))
    }

    @Test func focusRoomLibraryDimsAuditoriumBlockAndHighlightsDayHFloor1() throws {
        let controller = CampusMapController()
        let result = controller.focusRoom("Thư viện")
        guard case let .focused(room, building, _) = result else {
            Issue.record("Expected Thư viện to resolve to TV")
            return
        }

        #expect(room.id == "TV")
        let visibility = controller.visibleFloors(for: building)
        #expect(visibility.highlightedFloor == 1)
        #expect(visibility.auditoriumOpacity == 0.25)
        #expect(visibility.highlightedBlockIndices == [1])
    }

    @Test func focusRoomExamG506AndOfficeA303UpdateRoutesAndOriginGates() throws {
        let controller = CampusMapController()
        let examResult = controller.focusRoom("Phòng thi G506")
        guard case let .focused(g506, toaG, g506Route) = examResult else {
            Issue.record("Expected Phòng thi G506 to focus")
            return
        }
        #expect(g506.id == "G506")
        #expect(controller.selectedCampus == .cs2)
        #expect(try #require(g506Route).targetStairID == "12")

        let gVisibility = controller.visibleFloors(for: toaG)
        #expect(gVisibility.visibleFloors == [0, 1, 2, 3, 4, 5])
        #expect(gVisibility.hiddenFloors == [6])
        #expect(!gVisibility.showParapets)
        #expect(!gVisibility.showStairBulkheads)

        let officeResult = controller.focusRoom("P. A303")
        guard case let .focused(a303, _, initialRoute) = officeResult else {
            Issue.record("Expected P. A303 to focus")
            return
        }
        #expect(a303.id == "A303")
        #expect(controller.selectedCampus == .cs1)
        #expect(try #require(initialRoute).originGateID == "cong-nvt")

        controller.selectOriginGate("cong-ntt")
        let updatedRoute = try #require(controller.activeRoute)
        #expect(updatedRoute.originGateID == "cong-ntt")
        #expect(updatedRoute.targetStairID == "02")
        #expect(updatedRoute.nodeIDs != initialRoute?.nodeIDs)
    }

    @Test func focusRoomSynthesizesOnceAndRejectsUnknownCodeCleanly() {
        let controller = CampusMapController()
        let first = controller.focusRoom("B005")
        guard case let .focused(room, building, route) = first else {
            Issue.record("Expected B005 to synthesize")
            return
        }
        #expect(room.isSynthesized)
        #expect(building.id == "toaB")
        #expect(route?.targetStairID == "08")
        #expect(controller.synthesizedRooms.count == 1)

        // Focusing the same synthesized room again does not duplicate storage.
        _ = controller.focusRoom("B005")
        #expect(controller.synthesizedRooms.count == 1)

        let missing = controller.focusRoom("Z999")
        guard case let .notFound(raw, normalized) = missing else {
            Issue.record("Expected Z999 to return .notFound")
            return
        }
        #expect(raw == "Z999")
        #expect(normalized == "Z999")
        #expect(controller.selection?.id == "B005")
    }

    @Test func manualFloorScrubberOverridesBuildingAndRadarCutawayVisibility() throws {
        let controller = CampusMapController()
        let toaG = try #require(CampusCatalog.building(id: "toaG"))
        controller.select(.building(toaG))

        #expect(controller.selectedCampus == .cs2)
        #expect(controller.availableFloorScrubberLevels == [0, 1, 2, 3, 4, 5, 6])
        #expect(!controller.visibleFloors(for: toaG).isCutawayActive)

        controller.setManualFloor(3)
        let floor3 = controller.visibleFloors(for: toaG)
        #expect(floor3.isCutawayActive)
        #expect(floor3.highlightedFloor == 3)
        #expect(floor3.visibleFloors == [0, 1, 2, 3])
        #expect(floor3.hiddenFloors == [4, 5, 6])
        #expect(!floor3.showParapets)
        #expect(!floor3.showStairBulkheads)

        controller.stepManualFloor(by: 1)
        #expect(controller.manualFloorLevel == 4)

        controller.setManualFloor(99)
        #expect(controller.manualFloorLevel == 6)

        controller.setManualFloor(-3)
        #expect(controller.manualFloorLevel == 0)

        controller.setManualFloor(nil)
        let restored = controller.visibleFloors(for: toaG)
        #expect(!restored.isCutawayActive)
        #expect(restored.hiddenFloors.isEmpty)
        #expect(restored.showParapets)

        let radar1 = try #require(CampusCatalog.building(id: "radar1"))
        controller.select(.building(radar1))
        #expect(controller.visibleFloors(for: radar1).radarDomeOpacity == 1.0)

        controller.setManualFloor(1)
        let radarCut = controller.visibleFloors(for: radar1)
        #expect(radarCut.radarDomeOpacity == 0.1)
        #expect(radarCut.visibleFloors == [0, 1])
        #expect(radarCut.hiddenFloors == [2])
    }

    @Test func modeToggleCategoryFiltersEntitySelectionAndAppleMapsURLsWork() {
        let controller = CampusMapController()
        controller.setRenderMode(.twoD)
        #expect(controller.renderMode == .twoD)

        controller.toggleCategory(.wc)
        #expect(!controller.categoryFilters.contains(.wc))
        controller.setCategory(.wc, enabled: true)
        #expect(controller.categoryFilters.contains(.wc))

        controller.selectEntity(id: "st17")
        #expect(controller.selectedCampus == .cs2)
        #expect(controller.highlightedStairID == "17")
        #expect(controller.activeRoute?.originGateID == "cong-ch")

        let url = controller.appleMapsURLForCurrentOriginGate()
        #expect(url.host == "maps.apple.com")

        controller.clearSelection()
        #expect(controller.selection == nil)
        #expect(controller.activeRoute == nil)
    }

    @Test func focusRoomResolvesCongHoaPrefixedBuildingGRoomsToCS2ToaG() throws {
        let controller = CampusMapController(initialCampus: .cs1)
        let result = controller.focusRoom("CHG505")

        guard case let .focused(room, building, route) = result else {
            Issue.record("Expected CHG505 to resolve to G505 in toaG")
            return
        }

        #expect(room.id == "G505")
        #expect(room.code == "G505")
        #expect(room.floor == 5)
        #expect(building.id == "toaG")
        #expect(controller.selectedCampus == .cs2)
        let unwrappedRoute = try #require(route)
        #expect(unwrappedRoute.originGateID == "cong-ch")
        #expect(unwrappedRoute.targetStairID == "12")

        // Cataloged room G506 should also match when queried with CH prefix.
        let catalogResult = controller.focusRoom("CHG506")
        guard case let .focused(g506, _, _) = catalogResult else {
            Issue.record("Expected CHG506 to resolve to cataloged G506")
            return
        }
        #expect(g506.id == "G506")
        #expect(!g506.isSynthesized)

        let searchHits = CampusSearchEngine.search("CHG506", activeCampus: .cs1)
        #expect(searchHits.first?.badgeCode == "G506")
    }
}
