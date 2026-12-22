import Foundation

public struct WalkGraphEdge: Codable, Hashable, Sendable {
    public let from: String
    public let to: String

    public init(from: String, to: String) {
        self.from = from
        self.to = to
    }
}

public struct WalkGraphNeighbor: Hashable, Sendable {
    public let nodeID: String
    public let weight: Double

    public init(nodeID: String, weight: Double) {
        self.nodeID = nodeID
        self.weight = weight
    }
}

public struct CampusWalkGraph: Sendable {
    public let campus: CampusID
    public let waypoints: [String: MapPoint2D]
    public let vertices: [String: MapPoint2D]
    public let edges: [WalkGraphEdge]
    public let adjacency: [String: [WalkGraphNeighbor]]

    public init(
        campus: CampusID,
        waypoints: [String: MapPoint2D],
        stairs: [CampusStaircase],
        gates: [CampusGate],
        edges: [WalkGraphEdge]
    ) {
        self.campus = campus
        self.waypoints = waypoints
        self.edges = edges

        var allVertices = waypoints
        for stair in stairs {
            allVertices[stair.id] = stair.position
        }
        for gate in gates {
            allVertices[gate.id] = gate.position
        }
        self.vertices = allVertices

        var map: [String: [WalkGraphNeighbor]] = [:]
        for edge in edges {
            guard
                let start = allVertices[edge.from],
                let end = allVertices[edge.to]
            else { continue }
            let weight = start.distance(to: end)
            map[edge.from, default: []].append(WalkGraphNeighbor(nodeID: edge.to, weight: weight))
            map[edge.to, default: []].append(WalkGraphNeighbor(nodeID: edge.from, weight: weight))
        }
        for (nodeID, neighbors) in map {
            map[nodeID] = neighbors.sorted { $0.nodeID < $1.nodeID }
        }
        self.adjacency = map
    }

    /// Both renderers trace the same connections as the walking router.
    public var segments: [MapLineSegment2D] {
        edges.compactMap { edge in
            guard let start = vertices[edge.from], let end = vertices[edge.to], start != end else { return nil }
            return MapLineSegment2D(start: start, end: end)
        }
    }

    public func position(for nodeID: String) -> MapPoint2D? {
        vertices[nodeID]
    }
}

public enum CampusWalkGraphs: Sendable {
    public static let cs1 = CampusWalkGraph(
        campus: .cs1,
        waypoints: [
            "a": MapPoint2D(x: 740.0, y: 110.0),
            "b": MapPoint2D(x: 740.0, y: 180.0),
            "c": MapPoint2D(x: 625.0, y: 180.0),
            "d": MapPoint2D(x: 690.0, y: 182.0),
            "e": MapPoint2D(x: 812.0, y: 186.0),
            "f": MapPoint2D(x: 625.0, y: 278.0),
            "g": MapPoint2D(x: 812.0, y: 278.0),
            "k1": MapPoint2D(x: 590.0, y: 401.0),
            "k2": MapPoint2D(x: 625.0, y: 402.0),
            "k3": MapPoint2D(x: 671.0, y: 403.0),
            "k4": MapPoint2D(x: 690.0, y: 403.0),
            "k5": MapPoint2D(x: 715.0, y: 404.0),
            "k6": MapPoint2D(x: 812.0, y: 404.0),
            "k7": MapPoint2D(x: 836.0, y: 405.0),
            "p1": MapPoint2D(x: 668.0, y: 452.0),
            "p2": MapPoint2D(x: 660.0, y: 510.0),
            "s1": MapPoint2D(x: 535.0, y: 645.0),
            "s2": MapPoint2D(x: 560.0, y: 595.0),
            "s3": MapPoint2D(x: 578.0, y: 540.0),
            "s4": MapPoint2D(x: 628.0, y: 522.0),
            "s6": MapPoint2D(x: 720.0, y: 548.0),
            "s7": MapPoint2D(x: 800.0, y: 562.0),
            "s8": MapPoint2D(x: 830.0, y: 600.0),
        ],
        stairs: Campus1Catalog.stairs,
        gates: Campus1Catalog.gates,
        edges: [
            WalkGraphEdge(from: "cong-ntt", to: "a"),
            WalkGraphEdge(from: "a", to: "st09"),
            WalkGraphEdge(from: "a", to: "b"),
            WalkGraphEdge(from: "b", to: "c"),
            WalkGraphEdge(from: "b", to: "d"),
            WalkGraphEdge(from: "b", to: "e"),
            WalkGraphEdge(from: "c", to: "f"),
            WalkGraphEdge(from: "f", to: "k2"),
            WalkGraphEdge(from: "f", to: "st08"),
            WalkGraphEdge(from: "e", to: "g"),
            WalkGraphEdge(from: "g", to: "k6"),
            WalkGraphEdge(from: "g", to: "st07"),
            WalkGraphEdge(from: "d", to: "k4"),
            WalkGraphEdge(from: "k1", to: "k2"),
            WalkGraphEdge(from: "k2", to: "k3"),
            WalkGraphEdge(from: "k3", to: "k4"),
            WalkGraphEdge(from: "k4", to: "k5"),
            WalkGraphEdge(from: "k5", to: "k6"),
            WalkGraphEdge(from: "k6", to: "k7"),
            WalkGraphEdge(from: "k1", to: "st05"),
            WalkGraphEdge(from: "k5", to: "st02"),
            WalkGraphEdge(from: "k7", to: "st06"),
            WalkGraphEdge(from: "k7", to: "st03"),
            WalkGraphEdge(from: "k3", to: "p1"),
            WalkGraphEdge(from: "p1", to: "st02"),
            WalkGraphEdge(from: "p1", to: "p2"),
            WalkGraphEdge(from: "p2", to: "s4"),
            WalkGraphEdge(from: "s4", to: "s3"),
            WalkGraphEdge(from: "s3", to: "st04"),
            WalkGraphEdge(from: "s3", to: "s2"),
            WalkGraphEdge(from: "s2", to: "s1"),
            WalkGraphEdge(from: "s1", to: "cong-nvt"),
            WalkGraphEdge(from: "p2", to: "s6"),
            WalkGraphEdge(from: "s6", to: "s7"),
            WalkGraphEdge(from: "s7", to: "s8"),
            WalkGraphEdge(from: "s8", to: "st10"),
        ]
    )

    public static let cs2 = CampusWalkGraph(
        campus: .cs2,
        waypoints: [
            "r0": MapPoint2D(x: 140.0, y: 860.0),
            "r1": MapPoint2D(x: 207.0, y: 860.0),
            "v1": MapPoint2D(x: 207.0, y: 882.0),
            "r2": MapPoint2D(x: 207.0, y: 1032.0),
            "r3": MapPoint2D(x: 271.0, y: 1032.0),
            "r5": MapPoint2D(x: 467.0, y: 1032.0),
            "r7": MapPoint2D(x: 628.0, y: 1032.0),
            "rh": MapPoint2D(x: 646.0, y: 1032.0),
            "r8": MapPoint2D(x: 672.0, y: 1032.0),
            "g12": MapPoint2D(x: 280.0, y: 882.0),
            "g11": MapPoint2D(x: 467.0, y: 930.0),
            "g13": MapPoint2D(x: 628.0, y: 878.0),
            "k0": MapPoint2D(x: 725.0, y: 1005.0),
            "k1": MapPoint2D(x: 730.0, y: 919.0),
            "k2": MapPoint2D(x: 735.0, y: 878.0),
        ],
        stairs: Campus2Catalog.stairs,
        gates: Campus2Catalog.gates,
        edges: [
            WalkGraphEdge(from: "cong-ch", to: "r0"),
            WalkGraphEdge(from: "r0", to: "r1"),
            WalkGraphEdge(from: "r1", to: "v1"),
            WalkGraphEdge(from: "v1", to: "r2"),
            WalkGraphEdge(from: "v1", to: "g12"),
            WalkGraphEdge(from: "g12", to: "st12"),
            WalkGraphEdge(from: "r2", to: "r3"),
            WalkGraphEdge(from: "r3", to: "st17"),
            WalkGraphEdge(from: "r3", to: "r5"),
            WalkGraphEdge(from: "r5", to: "g11"),
            WalkGraphEdge(from: "g11", to: "st11"),
            WalkGraphEdge(from: "r5", to: "r7"),
            WalkGraphEdge(from: "r7", to: "g13"),
            WalkGraphEdge(from: "g13", to: "st13"),
            WalkGraphEdge(from: "r7", to: "rh"),
            WalkGraphEdge(from: "rh", to: "st16"),
            WalkGraphEdge(from: "rh", to: "r8"),
            WalkGraphEdge(from: "r8", to: "st18"),
            WalkGraphEdge(from: "r8", to: "k0"),
            WalkGraphEdge(from: "k0", to: "k1"),
            WalkGraphEdge(from: "k1", to: "st15"),
            WalkGraphEdge(from: "k1", to: "k2"),
            WalkGraphEdge(from: "k2", to: "st14"),
        ]
    )

    public static func graph(for campus: CampusID) -> CampusWalkGraph {
        switch campus {
        case .cs1: cs1
        case .cs2: cs2
        }
    }
}
