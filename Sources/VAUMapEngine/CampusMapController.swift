import Foundation
import Observation
import VAUCore

@MainActor
@Observable
public final class CampusMapController {
    public var selectedCampus: CampusID
    public var renderMode: MapRenderMode
    public var selection: MapSelection?
    public var manualFloorLevel: Int?
    public var originGateByCampus: [CampusID: String]
    public private(set) var activeRoute: WalkingRoute?
    public var categoryFilters: Set<MapCategory>
    public var searchQuery: String
    public private(set) var synthesizedRooms: [CampusRoom]

    public init(
        initialCampus: CampusID = .cs1,
        initialRenderMode: MapRenderMode = .threeD,
        categoryFilters: Set<MapCategory> = Set(MapCategory.allCases)
    ) {
        self.selectedCampus = initialCampus
        self.renderMode = initialRenderMode
        self.selection = nil
        self.manualFloorLevel = nil
        self.originGateByCampus = [
            .cs1: CampusCatalog.defaultGate(in: .cs1).id,
            .cs2: CampusCatalog.defaultGate(in: .cs2).id,
        ]
        self.activeRoute = nil
        self.categoryFilters = categoryFilters
        self.searchQuery = ""
        self.synthesizedRooms = []
    }

    public var currentCampusInfo: CampusInfo {
        CampusCatalog.campus(selectedCampus)
    }

    public var currentBuildings: [CampusBuilding] {
        CampusCatalog.buildings(in: selectedCampus)
    }

    public var currentStairs: [CampusStaircase] {
        CampusCatalog.stairs(in: selectedCampus)
    }

    public var currentGates: [CampusGate] {
        CampusCatalog.gates(in: selectedCampus)
    }

    public var allKnownRooms: [CampusRoom] {
        CampusCatalog.allRooms + synthesizedRooms
    }

    public var currentRooms: [CampusRoom] {
        allKnownRooms.filter { $0.campus == selectedCampus }
    }

    public var currentWCs: [CampusWC] {
        CampusCatalog.wcs(in: selectedCampus)
    }

    public var currentOriginGateID: String {
        originGateByCampus[selectedCampus] ?? CampusCatalog.defaultGate(in: selectedCampus).id
    }

    public var currentOriginGate: CampusGate {
        CampusCatalog.gate(id: currentOriginGateID) ?? CampusCatalog.defaultGate(in: selectedCampus)
    }

    public var selectedBuilding: CampusBuilding? {
        guard let buildingID = selection?.buildingID else { return nil }
        return CampusCatalog.building(id: buildingID)
    }

    public var availableFloorScrubberLevels: [Int] {
        selectedBuilding?.availableFloors ?? []
    }

    public var activeFloorLevel: Int? {
        guard let building = selectedBuilding else { return nil }
        return effectiveCutawayFloor(for: building)
    }

    /// Only pin surveyed positions. A synthesized room still routes via its staircase.
    public var floorPlanRooms: [CampusRoom] {
        guard let floor = activeFloorLevel, let building = selectedBuilding else { return [] }
        return currentRooms.filter { room in
            room.buildingID == building.id && room.floor == floor && room.position != nil
                && !room.isSynthesized && (room.id == selection?.id || categoryFilters.contains(room.category))
        }
    }

    public var highlightedStairID: String? {
        if let activeRoute {
            return activeRoute.targetStairID
        }
        switch selection {
        case let .stair(stair):
            return stair.code
        case let .room(room):
            return room.stairID
        case .building, .gate, .none:
            return nil
        }
    }

    public var searchResults: [MapSearchResult] {
        CampusSearchEngine.search(
            searchQuery,
            activeCampus: selectedCampus,
            categories: categoryFilters,
            includeBuildings: true,
            extraRooms: synthesizedRooms
        )
    }

    public func selectCampus(_ campus: CampusID, clearSelection: Bool = true) {
        selectedCampus = campus
        if clearSelection {
            selection = nil
            manualFloorLevel = nil
            activeRoute = nil
        }
    }

    public func setRenderMode(_ mode: MapRenderMode) {
        renderMode = mode
    }

    public func select(_ newSelection: MapSelection?) {
        guard let newSelection else {
            clearSelection()
            return
        }
        if newSelection.campus != selectedCampus {
            selectedCampus = newSelection.campus
        }
        selection = newSelection
        manualFloorLevel = nil
        recomputeActiveRoute()
    }

    public func selectEntity(id: String) {
        if let room = allKnownRooms.first(where: { $0.id == id }) {
            select(.room(room))
            return
        }
        if let building = CampusCatalog.building(id: id) {
            select(.building(building))
            return
        }
        if let stair = CampusCatalog.stair(id: id) {
            select(.stair(stair))
            return
        }
        if let gate = CampusCatalog.gate(id: id) {
            select(.gate(gate))
        }
    }

    public func selectOriginGate(_ gateID: String) {
        guard let gate = CampusCatalog.gate(id: gateID) else { return }
        originGateByCampus[gate.campus] = gate.id
        recomputeActiveRoute()
    }

    public func setManualFloor(_ floor: Int?) {
        guard let floor else {
            manualFloorLevel = nil
            return
        }
        guard let building = selectedBuilding, !building.availableFloors.isEmpty else {
            manualFloorLevel = nil
            return
        }
        let clamped = min(max(floor, building.availableFloors[0]), building.maxFloorIndex)
        manualFloorLevel = clamped
    }

    public func stepManualFloor(by delta: Int) {
        guard let building = selectedBuilding, !building.availableFloors.isEmpty else { return }
        let base = effectiveCutawayFloor(for: building) ?? building.maxFloorIndex
        setManualFloor(base + delta)
    }

    public func toggleCategory(_ category: MapCategory) {
        if categoryFilters.contains(category) {
            categoryFilters.remove(category)
        } else {
            categoryFilters.insert(category)
        }
    }

    public func setCategory(_ category: MapCategory, enabled: Bool) {
        if enabled {
            categoryFilters.insert(category)
        } else {
            categoryFilters.remove(category)
        }
    }

    public func clearSelection() {
        selection = nil
        manualFloorLevel = nil
        activeRoute = nil
    }

    @discardableResult
    public func focusRoom(_ raw: String) -> RoomFocusResult {
        let normalizedCode = RoomCodeNormalizer.normalize(raw)?.canonicalCode
        guard let room = CampusSearchEngine.resolveRoom(raw, existingRooms: allKnownRooms),
              let building = CampusCatalog.building(id: room.buildingID)
        else {
            return .notFound(rawInput: raw, normalizedCode: normalizedCode)
        }

        if room.isSynthesized && !synthesizedRooms.contains(where: { $0.id == room.id }) {
            synthesizedRooms.append(room)
        }

        selectedCampus = room.campus
        selection = .room(room)
        manualFloorLevel = nil
        recomputeActiveRoute()

        return .focused(room: room, building: building, route: activeRoute)
    }

    public func visibleFloors(for building: CampusBuilding) -> BuildingFloorVisibility {
        let floors = building.availableFloors
        guard let cutawayFloor = effectiveCutawayFloor(for: building) else {
            return BuildingFloorVisibility(
                buildingID: building.id,
                visibleFloors: floors,
                hiddenFloors: [],
                highlightedFloor: nil,
                isCutawayActive: false,
                showParapets: true,
                showStairBulkheads: true,
                radarDomeOpacity: 1.0,
                auditoriumOpacity: 1.0,
                highlightedBlockIndices: []
            )
        }

        let visible = floors.filter { $0 <= cutawayFloor }
        let hidden = floors.filter { $0 > cutawayFloor }
        let highlightedBlocks = highlightedBlockIndices(for: building, floor: cutawayFloor)
        let hasAuditorium = building.allBlocks.contains(where: \.isAuditorium)
        let auditoriumIndex = building.allBlocks.firstIndex(where: \.isAuditorium)
        let auditoriumHighlighted = auditoriumIndex.map { highlightedBlocks.contains($0) } ?? false
        let auditoriumOpacity = (hasAuditorium && !auditoriumHighlighted) ? 0.25 : 1.0

        return BuildingFloorVisibility(
            buildingID: building.id,
            visibleFloors: visible,
            hiddenFloors: hidden,
            highlightedFloor: cutawayFloor,
            isCutawayActive: true,
            showParapets: false,
            showStairBulkheads: false,
            radarDomeOpacity: building.isRadar ? 0.1 : 1.0,
            auditoriumOpacity: auditoriumOpacity,
            highlightedBlockIndices: highlightedBlocks
        )
    }

    public func appleMapsURL(for campus: CampusID? = nil) -> URL {
        CampusCatalog.appleMapsURL(for: campus ?? selectedCampus)
    }

    public func appleMapsURL(for gate: CampusGate) -> URL {
        CampusCatalog.appleMapsURL(for: gate)
    }

    public func appleMapsURLForCurrentOriginGate() -> URL {
        CampusCatalog.appleMapsURL(for: currentOriginGate)
    }

    private func effectiveCutawayFloor(for building: CampusBuilding) -> Int? {
        guard !building.availableFloors.isEmpty else { return nil }
        if let manualFloorLevel, selectedBuilding?.id == building.id {
            return min(max(manualFloorLevel, 0), building.maxFloorIndex)
        }
        if case let .room(room) = selection, room.buildingID == building.id {
            return min(max(room.floor, 0), building.maxFloorIndex)
        }
        return nil
    }

    private func highlightedBlockIndices(for building: CampusBuilding, floor: Int) -> Set<Int> {
        if building.isRadar {
            return [0]
        }

        if manualFloorLevel == nil,
           case let .room(room) = selection,
           room.buildingID == building.id,
           let pos = room.position {
            let hitIndices = building.allBlocks.enumerated().compactMap { index, block in
                block.contains(pos) ? index : nil
            }
            if !hitIndices.isEmpty {
                return Set(hitIndices)
            }
        }

        let matching = building.allBlocks.enumerated().compactMap { index, block -> Int? in
            guard !block.isParking else { return nil }
            if block.isAuditorium {
                return floor == 0 && manualFloorLevel != nil ? index : nil
            }
            return (block.baseFloor <= floor && floor < block.floorCount) ? index : nil
        }
        return Set(matching)
    }

    private func recomputeActiveRoute() {
        switch selection {
        case let .room(room):
            let gateID = originGateByCampus[room.campus] ?? CampusCatalog.defaultGate(in: room.campus).id
            activeRoute = DijkstraRouter.shortestRoute(fromGate: gateID, toRoom: room)
        case let .stair(stair):
            let gateID = originGateByCampus[stair.campus] ?? CampusCatalog.defaultGate(in: stair.campus).id
            activeRoute = DijkstraRouter.shortestRoute(fromGate: gateID, toStair: stair.code, in: stair.campus)
        case .building, .gate, .none:
            activeRoute = nil
        }
    }
}
