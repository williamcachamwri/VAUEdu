import Foundation

public enum CampusCatalog: Sendable {
    public static let allCampuses: [CampusInfo] = [
        Campus1Catalog.info,
        Campus2Catalog.info,
    ]

    public static let allBuildings: [CampusBuilding] =
        Campus1Catalog.buildings + Campus2Catalog.buildings

    public static let allStairs: [CampusStaircase] =
        Campus1Catalog.stairs + Campus2Catalog.stairs

    public static let allGates: [CampusGate] =
        Campus1Catalog.gates + Campus2Catalog.gates

    public static let allRooms: [CampusRoom] = CampusRoomsCatalog.rooms

    public static let allWCs: [CampusWC] =
        Campus1Catalog.wcs + Campus2Catalog.wcs

    public static let allTrees: [CampusTree] =
        Campus1Catalog.info.trees + Campus2Catalog.info.trees

    private static let buildingsByID: [String: CampusBuilding] = Dictionary(
        uniqueKeysWithValues: allBuildings.map { ($0.id, $0) }
    )

    private static let stairsByCode: [String: CampusStaircase] = Dictionary(
        uniqueKeysWithValues: allStairs.map { ($0.code, $0) }
    )

    private static let gatesByID: [String: CampusGate] = Dictionary(
        uniqueKeysWithValues: allGates.map { ($0.id, $0) }
    )

    private static let roomsByID: [String: CampusRoom] = Dictionary(
        uniqueKeysWithValues: allRooms.map { ($0.id, $0) }
    )

    public static func campus(_ id: CampusID) -> CampusInfo {
        switch id {
        case .cs1: Campus1Catalog.info
        case .cs2: Campus2Catalog.info
        }
    }

    public static func buildings(in campus: CampusID) -> [CampusBuilding] {
        switch campus {
        case .cs1: Campus1Catalog.buildings
        case .cs2: Campus2Catalog.buildings
        }
    }

    public static func building(id: String) -> CampusBuilding? {
        buildingsByID[id]
    }

    public static func stairs(in campus: CampusID) -> [CampusStaircase] {
        switch campus {
        case .cs1: Campus1Catalog.stairs
        case .cs2: Campus2Catalog.stairs
        }
    }

    public static func stair(code: String) -> CampusStaircase? {
        let stripped = code.hasPrefix("st") ? String(code.dropFirst(2)) : code
        return stairsByCode[stripped]
    }

    public static func stair(id: String) -> CampusStaircase? {
        stair(code: id)
    }

    public static func gates(in campus: CampusID) -> [CampusGate] {
        switch campus {
        case .cs1: Campus1Catalog.gates
        case .cs2: Campus2Catalog.gates
        }
    }

    public static func gate(id: String) -> CampusGate? {
        gatesByID[id]
    }

    public static func defaultGate(in campus: CampusID) -> CampusGate {
        let campusGates = gates(in: campus)
        return campusGates.first(where: \.isDefaultOrigin) ?? campusGates[0]
    }

    public static func rooms(in campus: CampusID) -> [CampusRoom] {
        allRooms.filter { $0.campus == campus }
    }

    public static func rooms(inBuilding buildingID: String) -> [CampusRoom] {
        allRooms.filter { $0.buildingID == buildingID }
    }

    public static func rooms(servedByStair stairCode: String) -> [CampusRoom] {
        let normalized = stairCode.hasPrefix("st") ? String(stairCode.dropFirst(2)) : stairCode
        return allRooms.filter { $0.stairID == normalized }
    }

    public static func room(id: String) -> CampusRoom? {
        roomsByID[id]
    }

    public static func wcs(in campus: CampusID) -> [CampusWC] {
        switch campus {
        case .cs1: Campus1Catalog.wcs
        case .cs2: Campus2Catalog.wcs
        }
    }

    public static func walkGraph(for campus: CampusID) -> CampusWalkGraph {
        CampusWalkGraphs.graph(for: campus)
    }

    public static func appleMapsURL(for campusID: CampusID) -> URL {
        let info = campus(campusID)
        return buildAppleMapsURL(
            destination: "Học viện Hàng không Việt Nam - \(info.name), \(info.address)",
            latitude: info.latitude,
            longitude: info.longitude
        )
    }

    public static func appleMapsURL(for gate: CampusGate) -> URL {
        let info = campus(gate.campus)
        return buildAppleMapsURL(
            destination: "Học viện Hàng không Việt Nam - \(gate.shortName), \(info.address)",
            latitude: gate.latitude,
            longitude: gate.longitude
        )
    }

    private static func buildAppleMapsURL(
        destination: String,
        latitude: Double,
        longitude: Double
    ) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        components.queryItems = [
            URLQueryItem(name: "daddr", value: destination),
            URLQueryItem(name: "ll", value: String(format: "%.5f,%.5f", latitude, longitude)),
            URLQueryItem(name: "dirflg", value: "w"),
        ]
        return components.url ?? URL(string: "https://maps.apple.com/")!
    }
}
