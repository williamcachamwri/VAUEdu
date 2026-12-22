import Foundation

public enum DijkstraRouter: Sendable {
    public static func shortestRoute(
        fromGate gateID: String,
        toStair stairCode: String,
        in campus: CampusID
    ) -> WalkingRoute? {
        let normalizedCode = stairCode.hasPrefix("st") ? String(stairCode.dropFirst(2)) : stairCode
        guard
            let gate = CampusCatalog.gate(id: gateID),
            gate.campus == campus,
            let stair = CampusCatalog.stair(code: normalizedCode),
            stair.campus == campus
        else { return nil }

        let graph = CampusCatalog.walkGraph(for: campus)
        guard let solved = solveDijkstra(in: graph, startNodeID: gate.id, goalNodeIDs: [stair.id]) else {
            return nil
        }

        return assembleRoute(
            campus: campus,
            originGate: gate,
            targetStair: stair,
            targetRoom: nil,
            nodeIDs: solved.nodeIDs,
            graphDistance: solved.distance,
            graph: graph
        )
    }

    public static func shortestRoute(
        fromGate gateID: String? = nil,
        toRoom room: CampusRoom
    ) -> WalkingRoute? {
        let resolvedGateID = gateID ?? CampusCatalog.defaultGate(in: room.campus).id
        guard
            let gate = CampusCatalog.gate(id: resolvedGateID),
            gate.campus == room.campus,
            let building = CampusCatalog.building(id: room.buildingID)
        else { return nil }

        let targetCodes: [String] = if let assignedStair = room.stairID {
            [assignedStair]
        } else {
            building.stairIDs
        }
        guard !targetCodes.isEmpty else { return nil }

        let goalSet = Set(targetCodes.map { "st\($0)" })
        let graph = CampusCatalog.walkGraph(for: room.campus)
        guard
            let solved = solveDijkstra(in: graph, startNodeID: gate.id, goalNodeIDs: goalSet),
            let reachedNodeID = solved.nodeIDs.last,
            let targetStair = CampusCatalog.stair(id: reachedNodeID)
        else { return nil }

        return assembleRoute(
            campus: room.campus,
            originGate: gate,
            targetStair: targetStair,
            targetRoom: room,
            nodeIDs: solved.nodeIDs,
            graphDistance: solved.distance,
            graph: graph
        )
    }

    private struct DijkstraSolution {
        let nodeIDs: [String]
        let distance: Double
    }

    private static func solveDijkstra(
        in graph: CampusWalkGraph,
        startNodeID: String,
        goalNodeIDs: Set<String>
    ) -> DijkstraSolution? {
        guard graph.position(for: startNodeID) != nil else { return nil }

        var distances: [String: Double] = [startNodeID: 0.0]
        var predecessors: [String: String] = [:]
        var visited: Set<String> = []

        while true {
            guard let current = nextUnvisitedNode(distances: distances, visited: visited) else {
                return nil
            }
            let currentDistance = distances[current] ?? .infinity

            if goalNodeIDs.contains(current) {
                var path = [current]
                while let first = path.first, let previous = predecessors[first] {
                    path.insert(previous, at: 0)
                }
                return DijkstraSolution(nodeIDs: path, distance: currentDistance)
            }

            visited.insert(current)
            for neighbor in graph.adjacency[current] ?? [] where !visited.contains(neighbor.nodeID) {
                let candidate = currentDistance + neighbor.weight
                let existing = distances[neighbor.nodeID] ?? .infinity
                if candidate + 1e-9 < existing {
                    distances[neighbor.nodeID] = candidate
                    predecessors[neighbor.nodeID] = current
                }
            }
        }
    }

    private static func nextUnvisitedNode(
        distances: [String: Double],
        visited: Set<String>
    ) -> String? {
        var bestNode: String?
        var bestDistance = Double.infinity

        for (nodeID, distance) in distances where !visited.contains(nodeID) {
            let isStrictlyShorter = distance + 1e-9 < bestDistance
            let isLexTieBreak = abs(distance - bestDistance) <= 1e-9
                && (bestNode.map { nodeID < $0 } ?? true)
            if isStrictlyShorter || isLexTieBreak {
                bestNode = nodeID
                bestDistance = distance
            }
        }
        return bestNode
    }

    private static func assembleRoute(
        campus: CampusID,
        originGate: CampusGate,
        targetStair: CampusStaircase,
        targetRoom: CampusRoom?,
        nodeIDs: [String],
        graphDistance: Double,
        graph: CampusWalkGraph
    ) -> WalkingRoute {
        let viewBox = CampusCatalog.campus(campus).viewBox
        let outdoor2D = nodeIDs.compactMap { graph.position(for: $0) }
        var full2D = outdoor2D
        var totalUnits = graphDistance

        if let roomPosition = targetRoom?.position, let stairPoint = outdoor2D.last {
            let indoorSpan = stairPoint.distance(to: roomPosition)
            if indoorSpan > 1e-3 {
                full2D.append(roomPosition)
                totalUnits += indoorSpan
            }
        }

        let elevation = MapElevationConstants.walkingPathElevation
        let outdoor3D = outdoor2D.map { viewBox.worldPosition(for: $0, elevation: elevation) }
        let full3D = full2D.map { viewBox.worldPosition(for: $0, elevation: elevation) }
        let meters = totalUnits * MapElevationConstants.metersPerMapUnit
        let seconds = max(10, Int((meters / MapElevationConstants.walkingSpeedMetersPerSecond).rounded()))

        let steps = buildSteps(
            originGate: originGate,
            targetStair: targetStair,
            targetRoom: targetRoom,
            nodeIDs: nodeIDs,
            outdoor2D: outdoor2D
        )

        return WalkingRoute(
            campus: campus,
            originGateID: originGate.id,
            targetStairID: targetStair.code,
            targetRoomID: targetRoom?.id,
            nodeIDs: nodeIDs,
            points2D: full2D,
            points3D: full3D,
            outdoorPoints2D: outdoor2D,
            outdoorPoints3D: outdoor3D,
            totalDistanceUnits: totalUnits,
            estimatedDistanceMeters: meters,
            estimatedWalkingSeconds: seconds,
            steps: steps
        )
    }

    private static func buildSteps(
        originGate: CampusGate,
        targetStair: CampusStaircase,
        targetRoom: CampusRoom?,
        nodeIDs: [String],
        outdoor2D: [MapPoint2D]
    ) -> [RouteStep] {
        guard outdoor2D.count >= 2 else { return [] }

        var steps: [RouteStep] = []
        let buildingName = CampusCatalog.building(id: targetStair.buildingID)?.name ?? targetStair.buildingID

        let firstStart = outdoor2D[0]
        let firstEnd = outdoor2D[1]
        let firstDist = firstStart.distance(to: firstEnd)
        let firstMeters = max(1, Int((firstDist * MapElevationConstants.metersPerMapUnit).rounded()))
        steps.append(
            RouteStep(
                id: 0,
                instructionVI: "Xuất phát từ \(originGate.shortName), đi thẳng khoảng \(firstMeters) m.",
                instructionEN: "Depart from \(originGate.shortName) and walk straight about \(firstMeters) m.",
                distanceUnits: firstDist,
                startPoint: firstStart,
                endPoint: firstEnd,
                targetNodeID: nodeIDs[1]
            )
        )

        for index in 1..<(outdoor2D.count - 1) {
            let prev = outdoor2D[index - 1]
            let curr = outdoor2D[index]
            let next = outdoor2D[index + 1]
            let segDist = curr.distance(to: next)
            let segMeters = max(1, Int((segDist * MapElevationConstants.metersPerMapUnit).rounded()))
            let turn = classifyTurn(previous: prev, current: curr, next: next)
            let isFinalOutdoorSegment = index == outdoor2D.count - 2

            let vi: String
            let en: String
            if isFinalOutdoorSegment {
                vi = "\(turn.viVerb) khoảng \(segMeters) m đến Cầu thang \(targetStair.code) (\(buildingName))."
                en = "\(turn.enVerb) for \(segMeters) m to Staircase \(targetStair.code) (\(buildingName))."
            } else {
                vi = "\(turn.viVerb) và đi tiếp khoảng \(segMeters) m."
                en = "\(turn.enVerb) and continue for \(segMeters) m."
            }

            steps.append(
                RouteStep(
                    id: steps.count,
                    instructionVI: vi,
                    instructionEN: en,
                    distanceUnits: segDist,
                    startPoint: curr,
                    endPoint: next,
                    targetNodeID: nodeIDs[index + 1]
                )
            )
        }

        if let room = targetRoom, let stairPoint = outdoor2D.last {
            let endPoint = room.position ?? stairPoint
            let indoorDist = stairPoint.distance(to: endPoint)
            let vi: String
            let en: String
            if room.floor == 0 {
                vi = "Đi vào \(room.name) (\(room.code)) tại Tầng trệt, \(buildingName)."
                en = "Enter \(room.name) (\(room.code)) on the Ground Floor of \(buildingName)."
            } else {
                vi = "Theo Cầu thang \(targetStair.code) lên Lầu \(room.floor) để đến \(room.name) (\(room.code))."
                en = "Take Staircase \(targetStair.code) to Floor \(room.floor) for \(room.name) (\(room.code))."
            }
            steps.append(
                RouteStep(
                    id: steps.count,
                    instructionVI: vi,
                    instructionEN: en,
                    distanceUnits: indoorDist,
                    startPoint: stairPoint,
                    endPoint: endPoint,
                    targetNodeID: room.id
                )
            )
        }

        return steps
    }

    private enum TurnDirection {
        case straight
        case left
        case right

        var viVerb: String {
            switch self {
            case .straight: "Tiếp tục đi thẳng"
            case .left: "Rẽ trái"
            case .right: "Rẽ phải"
            }
        }

        var enVerb: String {
            switch self {
            case .straight: "Continue straight"
            case .left: "Turn left"
            case .right: "Turn right"
            }
        }
    }

    private static func classifyTurn(
        previous: MapPoint2D,
        current: MapPoint2D,
        next: MapPoint2D
    ) -> TurnDirection {
        let dx1 = current.x - previous.x
        let dy1 = current.y - previous.y
        let dx2 = next.x - current.x
        let dy2 = next.y - current.y
        let mag1 = hypot(dx1, dy1)
        let mag2 = hypot(dx2, dy2)
        guard mag1 > 1e-6, mag2 > 1e-6 else { return .straight }

        // Map 2D coordinates increase +X East and +Y South, so a positive
        // cross product corresponds to a clockwise (right-hand) turn.
        let cross = (dx1 * dy2 - dy1 * dx2) / (mag1 * mag2)
        let dot = (dx1 * dx2 + dy1 * dy2) / (mag1 * mag2)
        let angleDegrees = abs(atan2(cross, dot)) * 180.0 / .pi

        guard angleDegrees >= 25.0 else { return .straight }
        return cross > 0.0 ? .right : .left
    }
}
