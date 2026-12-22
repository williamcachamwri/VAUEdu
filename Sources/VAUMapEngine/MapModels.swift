import Foundation

public enum CampusID: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case cs1
    case cs2

    public var id: String { rawValue }
}

public struct MapPoint2D: Codable, Hashable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: MapPoint2D) -> Double {
        hypot(other.x - x, other.y - y)
    }
}

public struct MapPoint3D: Codable, Hashable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

public struct MapLineSegment2D: Codable, Hashable, Sendable {
    public let start: MapPoint2D
    public let end: MapPoint2D

    public init(start: MapPoint2D, end: MapPoint2D) {
        self.start = start
        self.end = end
    }
}

public struct MapViewBox: Codable, Hashable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var originX: Double { x + width / 2.0 }
    public var originZ: Double { y + height / 2.0 }
    public var maxSpan: Double { max(width, height) }

    public func worldPosition(for point: MapPoint2D, elevation: Double = 0.0) -> MapPoint3D {
        MapPoint3D(
            x: point.x - originX,
            y: elevation,
            z: point.y - originZ
        )
    }
}

public enum MapCategory: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case department
    case lab
    case stair
    case gate
    case wc

    public var id: String { rawValue }

    public var displayNameVI: String {
        switch self {
        case .department: "Văn phòng / phòng ban"
        case .lab: "Phòng máy"
        case .stair: "Cầu thang"
        case .gate: "Cổng vào"
        case .wc: "WC"
        }
    }

    public var displayNameEN: String {
        switch self {
        case .department: "Offices & Departments"
        case .lab: "Computer Labs"
        case .stair: "Staircases"
        case .gate: "Gates"
        case .wc: "Restrooms"
        }
    }
}

public enum MapRenderMode: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case threeD
    case twoD

    public var id: String { rawValue }
}

public enum MapGeometry2D: Sendable {
    public static func polygonContains(_ point: MapPoint2D, polygon: [MapPoint2D]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var previousIndex = polygon.count - 1

        for index in polygon.indices {
            let current = polygon[index]
            let previous = polygon[previousIndex]
            let crossesY = (current.y > point.y) != (previous.y > point.y)
            if crossesY {
                let slopeX = (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y)
                if point.x < slopeX + current.x {
                    inside.toggle()
                }
            }
            previousIndex = index
        }

        return inside
    }
}

public struct BuildingArchSpec: Codable, Hashable, Sendable {
    public let frontStart: MapPoint2D
    public let frontEnd: MapPoint2D
    public let backStart: MapPoint2D
    public let backEnd: MapPoint2D
    public let springHeight: Double

    public init(
        frontStart: MapPoint2D,
        frontEnd: MapPoint2D,
        backStart: MapPoint2D,
        backEnd: MapPoint2D,
        springHeight: Double = 2.5
    ) {
        self.frontStart = frontStart
        self.frontEnd = frontEnd
        self.backStart = backStart
        self.backEnd = backEnd
        self.springHeight = springHeight
    }

    public var spanWidth: Double {
        (frontStart.distance(to: frontEnd) + backStart.distance(to: backEnd)) / 2.0
    }

    public var frontMidpoint: MapPoint2D {
        MapPoint2D(
            x: (frontStart.x + frontEnd.x) / 2.0,
            y: (frontStart.y + frontEnd.y) / 2.0
        )
    }

    public var backMidpoint: MapPoint2D {
        MapPoint2D(
            x: (backStart.x + backEnd.x) / 2.0,
            y: (backStart.y + backEnd.y) / 2.0
        )
    }

    public var depth: Double {
        frontMidpoint.distance(to: backMidpoint)
    }

    public var center2D: MapPoint2D {
        let m1 = frontMidpoint
        let m2 = backMidpoint
        return MapPoint2D(x: (m1.x + m2.x) / 2.0, y: (m1.y + m2.y) / 2.0)
    }

    public var yawRadians: Double {
        // Preserves the active orientation from bando.html after removing its dead overwrite.
        let m1 = frontMidpoint
        let m2 = backMidpoint
        return atan2(-(m2.y - m1.y), m2.x - m1.x) + (.pi / 2.0)
    }
}

public struct RadarTowerSpec: Codable, Hashable, Sendable {
    public let center: MapPoint2D
    public let footprintRadius: Double
    public let domeRadius: Double
    public let bodyRadius: Double
    public let columnCount: Int
    public let columnOrbitRatio: Double
    public let columnWidth: Double
    public let ringBeamHeights: [Double]
    public let coreRadiusRatio: Double
    public let upperFloorCount: Int
    public let windowsPerFloor: Int
    public let groundHeight: Double
    public let floorHeight: Double
    public let domePolarFraction: Double

    public init(
        center: MapPoint2D,
        footprintRadius: Double = 40.0,
        domeRadius: Double = 22.0,
        bodyRadius: Double = 18.92,
        columnCount: Int = 8,
        columnOrbitRatio: Double = 0.8,
        columnWidth: Double = 2.2,
        ringBeamHeights: [Double] = [24.4 * 0.35, 24.4 * 0.7],
        coreRadiusRatio: Double = 0.22,
        upperFloorCount: Int = 2,
        windowsPerFloor: Int = 8,
        groundHeight: Double = 24.4,
        floorHeight: Double = 8.9,
        domePolarFraction: Double = 0.62
    ) {
        self.center = center
        self.footprintRadius = footprintRadius
        self.domeRadius = domeRadius
        self.bodyRadius = bodyRadius
        self.columnCount = columnCount
        self.columnOrbitRatio = columnOrbitRatio
        self.columnWidth = columnWidth
        self.ringBeamHeights = ringBeamHeights
        self.coreRadiusRatio = coreRadiusRatio
        self.upperFloorCount = upperFloorCount
        self.windowsPerFloor = windowsPerFloor
        self.groundHeight = groundHeight
        self.floorHeight = floorHeight
        self.domePolarFraction = domePolarFraction
    }

    public var topFloorElevation: Double {
        groundHeight + Double(upperFloorCount) * floorHeight
    }

    public var totalHeight: Double {
        topFloorElevation + domeRadius * 1.37
    }

    public func contains(_ point: MapPoint2D) -> Bool {
        center.distance(to: point) <= footprintRadius
    }

    public func floorElevation(for floor: Int) -> Double {
        guard floor > 0 else { return 0.0 }
        return groundHeight + Double(floor - 1) * floorHeight
    }
}

public struct BuildingBlockSpec: Codable, Hashable, Sendable {
    public let name: String?
    public let polygon: [MapPoint2D]
    public let floorCount: Int
    public let baseFloor: Int
    public let hasTerrace: Bool
    public let isAuditorium: Bool
    public let recessedGroundPolygon: [MapPoint2D]?
    public let columns: [MapPoint2D]
    public let autoGenerateColumns: Bool
    public let corePosition: MapPoint2D?
    public let barrelArch: BuildingArchSpec?
    public let radarCircle: RadarTowerSpec?
    public let isParking: Bool
    public let isSkybridge: Bool

    public init(
        name: String? = nil,
        polygon: [MapPoint2D] = [],
        floorCount: Int,
        baseFloor: Int = 0,
        hasTerrace: Bool = false,
        isAuditorium: Bool = false,
        recessedGroundPolygon: [MapPoint2D]? = nil,
        columns: [MapPoint2D] = [],
        autoGenerateColumns: Bool = false,
        corePosition: MapPoint2D? = nil,
        barrelArch: BuildingArchSpec? = nil,
        radarCircle: RadarTowerSpec? = nil,
        isParking: Bool = false,
        isSkybridge: Bool = false
    ) {
        self.name = name
        self.polygon = polygon
        self.floorCount = floorCount
        self.baseFloor = baseFloor
        self.hasTerrace = hasTerrace
        self.isAuditorium = isAuditorium
        self.recessedGroundPolygon = recessedGroundPolygon
        self.columns = columns
        self.autoGenerateColumns = autoGenerateColumns
        self.corePosition = corePosition
        self.barrelArch = barrelArch
        self.radarCircle = radarCircle
        self.isParking = isParking
        self.isSkybridge = isSkybridge
    }

    public func contains(_ point: MapPoint2D) -> Bool {
        if let radarCircle {
            return radarCircle.contains(point)
        }
        return MapGeometry2D.polygonContains(point, polygon: polygon)
    }

    public func roofElevation(
        floorHeight: Double = 7.0,
        auditoriumHeight: Double = 18.0,
        parapetHeight: Double = 2.0
    ) -> Double {
        if let radarCircle {
            return radarCircle.totalHeight
        }
        if isParking {
            return 0.6
        }
        if isAuditorium {
            return auditoriumHeight
        }
        let structuralHeight = Double(floorCount) * floorHeight
        return structuralHeight + (hasTerrace ? parapetHeight : 0.0)
    }

    public func autoGeneratedColumnPositions(
        stepX: Double = 12.0,
        stepY: Double = 13.0,
        insetMargin: Double = 3.0
    ) -> [MapPoint2D] {
        guard autoGenerateColumns, !polygon.isEmpty else { return [] }
        guard
            let minX = polygon.map(\.x).min(),
            let maxX = polygon.map(\.x).max(),
            let minY = polygon.map(\.y).min(),
            let maxY = polygon.map(\.y).max()
        else { return [] }

        var positions: [MapPoint2D] = []
        var x = minX + 5.0
        while x < maxX {
            var y = minY + 5.0
            while y < maxY {
                let candidate = MapPoint2D(x: x, y: y)
                if isInteriorColumnSpot(candidate, margin: insetMargin) {
                    positions.append(candidate)
                }
                y += stepY
            }
            x += stepX
        }
        return positions
    }

    private func isInteriorColumnSpot(_ point: MapPoint2D, margin: Double) -> Bool {
        let probes = [
            point,
            MapPoint2D(x: point.x + margin, y: point.y),
            MapPoint2D(x: point.x - margin, y: point.y),
            MapPoint2D(x: point.x, y: point.y + margin),
            MapPoint2D(x: point.x, y: point.y - margin),
        ]
        return probes.allSatisfy { MapGeometry2D.polygonContains($0, polygon: polygon) }
    }
}

public struct BuildingLabelSpec: Codable, Hashable, Sendable {
    public let text: String
    public let position: MapPoint2D
    public let isProminent: Bool

    public var compactText: String {
        for prefix in ["TÒA NHÀ ", "HỘI TRƯỜNG ", "DÃY "] where text.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count))
        }
        if text == "KHU ĐỂ XE" { return "P" }
        return text.replacingOccurrences(of: "RADAR ", with: "R")
    }

    public init(text: String, position: MapPoint2D, isProminent: Bool = false) {
        self.text = text
        self.position = position
        self.isProminent = isProminent
    }
}

public struct CampusBuilding: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let campus: CampusID
    public let name: String
    public let shortCode: String
    public let imageAssetID: String
    public let scaleDescription: String
    public let description: String
    public let blocks: [BuildingBlockSpec]
    public let skybridges: [BuildingBlockSpec]
    public let radarSpec: RadarTowerSpec?
    public let isParking: Bool
    public let stairIDs: [String]
    public let labels: [BuildingLabelSpec]

    public init(
        id: String,
        campus: CampusID,
        name: String,
        shortCode: String,
        imageAssetID: String,
        scaleDescription: String,
        description: String,
        blocks: [BuildingBlockSpec],
        skybridges: [BuildingBlockSpec] = [],
        radarSpec: RadarTowerSpec? = nil,
        isParking: Bool = false,
        stairIDs: [String] = [],
        labels: [BuildingLabelSpec] = []
    ) {
        self.id = id
        self.campus = campus
        self.name = name
        self.shortCode = shortCode
        self.imageAssetID = imageAssetID
        self.scaleDescription = scaleDescription
        self.description = description
        self.blocks = blocks
        self.skybridges = skybridges
        self.radarSpec = radarSpec
        self.isParking = isParking
        self.stairIDs = stairIDs
        self.labels = labels
    }

    public var allBlocks: [BuildingBlockSpec] {
        blocks + skybridges
    }

    public var isRadar: Bool {
        radarSpec != nil
    }

    public var maxFloorCount: Int {
        if let radarSpec {
            return radarSpec.upperFloorCount + 1
        }
        return allBlocks.map(\.floorCount).max() ?? 0
    }

    public var maxFloorIndex: Int {
        max(0, maxFloorCount - 1)
    }

    public var availableFloors: [Int] {
        guard !isParking, maxFloorCount > 0 else { return [] }
        return Array(0...maxFloorIndex)
    }

    public var anchorPoint: MapPoint2D {
        if let radarSpec {
            return radarSpec.center
        }
        if let firstLabel = labels.first {
            return firstLabel.position
        }
        return blocks.first?.polygon.first ?? MapPoint2D(x: 0, y: 0)
    }

    public func contains(_ point: MapPoint2D) -> Bool {
        if let radarSpec {
            return radarSpec.contains(point)
        }
        return allBlocks.contains { $0.contains(point) }
    }

    public func floorElevation(for floor: Int, floorHeight: Double = 7.0) -> Double {
        if let radarSpec {
            return radarSpec.floorElevation(for: floor)
        }
        return Double(max(0, floor)) * floorHeight
    }

    public func roofElevation(
        at point: MapPoint2D,
        floorHeight: Double = 7.0,
        auditoriumHeight: Double = 18.0,
        parapetHeight: Double = 2.0
    ) -> Double {
        if let radarSpec {
            return radarSpec.totalHeight
        }
        if let matching = allBlocks.first(where: { $0.contains(point) }) {
            return matching.roofElevation(
                floorHeight: floorHeight,
                auditoriumHeight: auditoriumHeight,
                parapetHeight: parapetHeight
            )
        }
        return allBlocks
            .map {
                $0.roofElevation(
                    floorHeight: floorHeight,
                    auditoriumHeight: auditoriumHeight,
                    parapetHeight: 0.0
                )
            }
            .max() ?? 0.0
    }
}

public struct StairShaftSpec: Codable, Hashable, Sendable {
    public let rotationDegrees: Double
    public let offsetX: Double
    public let offsetY: Double
    public let width: Double
    public let depth: Double
    public let servedFloors: Int
    public let flightCount: Int
    public let isIndoor: Bool
    public let hasRooftopBulkhead: Bool
    public let hasOutdoorCanopy: Bool
    public let stepsPerFlight: Int
    public let baseElevation: Double
    public let topElevation: Double

    public init(
        rotationDegrees: Double,
        offsetX: Double = 0.0,
        offsetY: Double = 0.0,
        width: Double = 9.0,
        depth: Double = 5.5,
        servedFloors: Int,
        flightCount: Int,
        isIndoor: Bool,
        hasRooftopBulkhead: Bool,
        hasOutdoorCanopy: Bool,
        stepsPerFlight: Int = 9,
        baseElevation: Double = 0.0,
        topElevation: Double
    ) {
        self.rotationDegrees = rotationDegrees
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.width = width
        self.depth = depth
        self.servedFloors = servedFloors
        self.flightCount = flightCount
        self.isIndoor = isIndoor
        self.hasRooftopBulkhead = hasRooftopBulkhead
        self.hasOutdoorCanopy = hasOutdoorCanopy
        self.stepsPerFlight = stepsPerFlight
        self.baseElevation = baseElevation
        self.topElevation = topElevation
    }
}

public struct CampusStaircase: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let campus: CampusID
    public let buildingID: String
    public let position: MapPoint2D
    public let shaft: StairShaftSpec

    public init(
        code: String,
        campus: CampusID,
        buildingID: String,
        position: MapPoint2D,
        shaft: StairShaftSpec
    ) {
        self.id = "st\(code)"
        self.code = code
        self.campus = campus
        self.buildingID = buildingID
        self.position = position
        self.shaft = shaft
    }

    public var name: String {
        "Cầu thang \(code)"
    }

    public var effectivePosition: MapPoint2D {
        MapPoint2D(x: position.x + shaft.offsetX, y: position.y + shaft.offsetY)
    }
}

public struct CampusGate: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let campus: CampusID
    public let pinCode: String
    public let name: String
    public let shortName: String
    public let position: MapPoint2D
    public let entryArrowStart: MapPoint2D
    public let entryArrowEnd: MapPoint2D
    public let note: String
    public let isDefaultOrigin: Bool
    public let latitude: Double
    public let longitude: Double

    public init(
        id: String,
        campus: CampusID,
        pinCode: String = "01",
        name: String,
        shortName: String,
        position: MapPoint2D,
        entryArrowStart: MapPoint2D,
        entryArrowEnd: MapPoint2D,
        note: String,
        isDefaultOrigin: Bool,
        latitude: Double,
        longitude: Double
    ) {
        self.id = id
        self.campus = campus
        self.pinCode = pinCode
        self.name = name
        self.shortName = shortName
        self.position = position
        self.entryArrowStart = entryArrowStart
        self.entryArrowEnd = entryArrowEnd
        self.note = note
        self.isDefaultOrigin = isDefaultOrigin
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct CampusRoom: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let alternateCodes: [String]
    public let name: String
    public let kind: String?
    public let category: MapCategory
    public let campus: CampusID
    public let buildingID: String
    public let floor: Int
    public let floorNote: String
    public let stairID: String?
    public let position: MapPoint2D?
    public let keywords: [String]
    public let officeHours: String?
    public let services: [String]
    public let isSynthesized: Bool

    public init(
        id: String,
        code: String,
        alternateCodes: [String] = [],
        name: String,
        kind: String? = nil,
        category: MapCategory,
        campus: CampusID,
        buildingID: String,
        floor: Int,
        floorNote: String,
        stairID: String? = nil,
        position: MapPoint2D? = nil,
        keywords: [String] = [],
        officeHours: String? = nil,
        services: [String] = [],
        isSynthesized: Bool = false
    ) {
        self.id = id
        self.code = code
        self.alternateCodes = alternateCodes
        self.name = name
        self.kind = kind
        self.category = category
        self.campus = campus
        self.buildingID = buildingID
        self.floor = floor
        self.floorNote = floorNote
        self.stairID = stairID
        self.position = position
        self.keywords = keywords
        self.officeHours = officeHours
        self.services = services
        self.isSynthesized = isSynthesized
    }

    public var floorDisplayVI: String {
        floor == 0 ? "Tầng trệt" : "Lầu \(floor)"
    }

    public var floorDisplayEN: String {
        floor == 0 ? "Ground Floor" : "Floor \(floor)"
    }

    public var allLookupCodes: [String] {
        var codes = [id, code]
        codes.append(contentsOf: alternateCodes)
        return codes
    }
}

public struct CampusWC: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let campus: CampusID
    public let position: MapPoint2D
    public let buildingID: String?

    public init(id: String, campus: CampusID, position: MapPoint2D, buildingID: String? = nil) {
        self.id = id
        self.campus = campus
        self.position = position
        self.buildingID = buildingID
    }
}

public struct CampusTree: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let campus: CampusID
    public let position: MapPoint2D
    public let radius: Double

    public init(id: String, campus: CampusID, position: MapPoint2D, radius: Double) {
        self.id = id
        self.campus = campus
        self.position = position
        self.radius = radius
    }
}

public struct CampusGreenZone: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let campus: CampusID
    public let polygon: [MapPoint2D]
    public let isCourt: Bool
    public let courtBoundary: [MapPoint2D]
    public let courtLines: [MapLineSegment2D]

    public init(
        id: String,
        campus: CampusID,
        polygon: [MapPoint2D],
        isCourt: Bool = false,
        courtBoundary: [MapPoint2D] = [],
        courtLines: [MapLineSegment2D] = []
    ) {
        self.id = id
        self.campus = campus
        self.polygon = polygon
        self.isCourt = isCourt
        self.courtBoundary = courtBoundary
        self.courtLines = courtLines
    }
}

public struct CampusRoadLabel: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let campus: CampusID
    public let text: String
    public let position: MapPoint2D
    public let rotationDegrees: Double

    public init(
        id: String,
        campus: CampusID,
        text: String,
        position: MapPoint2D,
        rotationDegrees: Double
    ) {
        self.id = id
        self.campus = campus
        self.text = text
        self.position = position
        self.rotationDegrees = rotationDegrees
    }
}

public struct CampusInfo: Codable, Hashable, Sendable, Identifiable {
    public let id: CampusID
    public let name: String
    public let address: String
    public let streetContext: String
    public let viewBox: MapViewBox
    public let boundary: [MapPoint2D]
    public let internalRoadPolygon: [MapPoint2D]
    public let greenZones: [CampusGreenZone]
    public let trees: [CampusTree]
    public let roadLabels: [CampusRoadLabel]
    public let latitude: Double
    public let longitude: Double

    public init(
        id: CampusID,
        name: String,
        address: String,
        streetContext: String,
        viewBox: MapViewBox,
        boundary: [MapPoint2D],
        internalRoadPolygon: [MapPoint2D] = [],
        greenZones: [CampusGreenZone] = [],
        trees: [CampusTree] = [],
        roadLabels: [CampusRoadLabel] = [],
        latitude: Double,
        longitude: Double
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.streetContext = streetContext
        self.viewBox = viewBox
        self.boundary = boundary
        self.internalRoadPolygon = internalRoadPolygon
        self.greenZones = greenZones
        self.trees = trees
        self.roadLabels = roadLabels
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum MapSelection: Hashable, Sendable {
    case building(CampusBuilding)
    case room(CampusRoom)
    case stair(CampusStaircase)
    case gate(CampusGate)

    public var id: String {
        switch self {
        case let .building(building): building.id
        case let .room(room): room.id
        case let .stair(stair): stair.id
        case let .gate(gate): gate.id
        }
    }

    public var campus: CampusID {
        switch self {
        case let .building(building): building.campus
        case let .room(room): room.campus
        case let .stair(stair): stair.campus
        case let .gate(gate): gate.campus
        }
    }

    public var buildingID: String? {
        switch self {
        case let .building(building): building.id
        case let .room(room): room.buildingID
        case let .stair(stair): stair.buildingID
        case .gate: nil
        }
    }

    public var title: String {
        switch self {
        case let .building(building): building.name
        case let .room(room): room.name
        case let .stair(stair): stair.name
        case let .gate(gate): gate.name
        }
    }
}

public struct RouteStep: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let instructionVI: String
    public let instructionEN: String
    public let distanceUnits: Double
    public let startPoint: MapPoint2D
    public let endPoint: MapPoint2D
    public let targetNodeID: String?

    public init(
        id: Int,
        instructionVI: String,
        instructionEN: String,
        distanceUnits: Double,
        startPoint: MapPoint2D,
        endPoint: MapPoint2D,
        targetNodeID: String? = nil
    ) {
        self.id = id
        self.instructionVI = instructionVI
        self.instructionEN = instructionEN
        self.distanceUnits = distanceUnits
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.targetNodeID = targetNodeID
    }
}

public struct WalkingRoute: Codable, Hashable, Sendable {
    public let campus: CampusID
    public let originGateID: String
    public let targetStairID: String
    public let targetRoomID: String?
    public let nodeIDs: [String]
    public let points2D: [MapPoint2D]
    public let points3D: [MapPoint3D]
    public let outdoorPoints2D: [MapPoint2D]
    public let outdoorPoints3D: [MapPoint3D]
    public let totalDistanceUnits: Double
    public let estimatedDistanceMeters: Double
    public let estimatedWalkingSeconds: Int
    public let steps: [RouteStep]

    public init(
        campus: CampusID,
        originGateID: String,
        targetStairID: String,
        targetRoomID: String? = nil,
        nodeIDs: [String],
        points2D: [MapPoint2D],
        points3D: [MapPoint3D],
        outdoorPoints2D: [MapPoint2D],
        outdoorPoints3D: [MapPoint3D],
        totalDistanceUnits: Double,
        estimatedDistanceMeters: Double,
        estimatedWalkingSeconds: Int,
        steps: [RouteStep]
    ) {
        self.campus = campus
        self.originGateID = originGateID
        self.targetStairID = targetStairID
        self.targetRoomID = targetRoomID
        self.nodeIDs = nodeIDs
        self.points2D = points2D
        self.points3D = points3D
        self.outdoorPoints2D = outdoorPoints2D
        self.outdoorPoints3D = outdoorPoints3D
        self.totalDistanceUnits = totalDistanceUnits
        self.estimatedDistanceMeters = estimatedDistanceMeters
        self.estimatedWalkingSeconds = estimatedWalkingSeconds
        self.steps = steps
    }
}

public enum RoomFocusResult: Hashable, Sendable {
    case focused(room: CampusRoom, building: CampusBuilding, route: WalkingRoute?)
    case notFound(rawInput: String, normalizedCode: String?)
}

public struct BuildingFloorVisibility: Equatable, Hashable, Sendable {
    public let buildingID: String
    public let visibleFloors: [Int]
    public let hiddenFloors: [Int]
    public let highlightedFloor: Int?
    public let isCutawayActive: Bool
    public let showParapets: Bool
    public let showStairBulkheads: Bool
    public let radarDomeOpacity: Double
    public let auditoriumOpacity: Double
    public let highlightedBlockIndices: Set<Int>

    public init(
        buildingID: String,
        visibleFloors: [Int],
        hiddenFloors: [Int],
        highlightedFloor: Int?,
        isCutawayActive: Bool,
        showParapets: Bool,
        showStairBulkheads: Bool,
        radarDomeOpacity: Double,
        auditoriumOpacity: Double,
        highlightedBlockIndices: Set<Int>
    ) {
        self.buildingID = buildingID
        self.visibleFloors = visibleFloors
        self.hiddenFloors = hiddenFloors
        self.highlightedFloor = highlightedFloor
        self.isCutawayActive = isCutawayActive
        self.showParapets = showParapets
        self.showStairBulkheads = showStairBulkheads
        self.radarDomeOpacity = radarDomeOpacity
        self.auditoriumOpacity = auditoriumOpacity
        self.highlightedBlockIndices = highlightedBlockIndices
    }
}
