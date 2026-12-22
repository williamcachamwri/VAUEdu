import Foundation
import Testing
@testable import VAUMapEngine

@Suite("Campus Walk Graphs & Dijkstra Routing")
struct CampusRoutingTests {
    @Test func walkGraphsPreserveExactVertexAndEdgeCounts() {
        let cs1Graph = CampusCatalog.walkGraph(for: .cs1)
        #expect(cs1Graph.waypoints.count == 23)
        #expect(cs1Graph.vertices.count == 34)
        #expect(cs1Graph.edges.count == 36)

        let cs2Graph = CampusCatalog.walkGraph(for: .cs2)
        #expect(cs2Graph.waypoints.count == 15)
        #expect(cs2Graph.vertices.count == 24)
        #expect(cs2Graph.edges.count == 23)

        for graph in [cs1Graph, cs2Graph] {
            for edge in graph.edges {
                #expect(graph.position(for: edge.from) != nil)
                #expect(graph.position(for: edge.to) != nil)
            }
        }
    }

    @Test func everyCampus1GateReachesEveryCampus1Staircase() throws {
        let cs1Gates = CampusCatalog.gates(in: .cs1)
        let cs1Stairs = CampusCatalog.stairs(in: .cs1)
        let cs1Box = CampusCatalog.campus(.cs1).viewBox

        for gate in cs1Gates {
            for stair in cs1Stairs {
                let route = try #require(
                    DijkstraRouter.shortestRoute(fromGate: gate.id, toStair: stair.code, in: .cs1)
                )
                #expect(route.originGateID == gate.id)
                #expect(route.targetStairID == stair.code)
                #expect(route.nodeIDs.first == gate.id)
                #expect(route.nodeIDs.last == stair.id)
                #expect(route.points2D.count == route.nodeIDs.count)
                #expect(route.points3D.count == route.points2D.count)
                #expect(route.totalDistanceUnits > 0)
                #expect(route.estimatedDistanceMeters > 0)
                #expect(route.estimatedWalkingSeconds >= 10)
                #expect(!route.steps.isEmpty)

                for (pt2D, pt3D) in zip(route.points2D, route.points3D) {
                    let expected3D = cs1Box.worldPosition(
                        for: pt2D,
                        elevation: MapElevationConstants.walkingPathElevation
                    )
                    #expect(pt3D == expected3D)
                }
            }
        }
    }

    @Test func campus2GateReachesEveryCampus2StaircaseIncludingRadars() throws {
        let cs2Stairs = CampusCatalog.stairs(in: .cs2)
        let cs2Box = CampusCatalog.campus(.cs2).viewBox

        for stair in cs2Stairs {
            let route = try #require(
                DijkstraRouter.shortestRoute(fromGate: "cong-ch", toStair: stair.code, in: .cs2)
            )
            #expect(route.originGateID == "cong-ch")
            #expect(route.targetStairID == stair.code)
            #expect(route.nodeIDs.first == "cong-ch")
            #expect(route.nodeIDs.last == stair.id)
            #expect(route.totalDistanceUnits > 0)
            #expect(!route.steps.isEmpty)

            for (pt2D, pt3D) in zip(route.points2D, route.points3D) {
                let expected3D = cs2Box.worldPosition(
                    for: pt2D,
                    elevation: MapElevationConstants.walkingPathElevation
                )
                #expect(pt3D == expected3D)
            }
        }
    }

    @Test func everyCatalogedRoomIsRoutableFromEveryGateOnItsCampus() throws {
        for room in CampusCatalog.allRooms {
            for gate in CampusCatalog.gates(in: room.campus) {
                let route = try #require(DijkstraRouter.shortestRoute(fromGate: gate.id, toRoom: room))
                #expect(route.originGateID == gate.id)
                #expect(route.targetRoomID == room.id)
                #expect(route.outdoorPoints2D.count >= 2)
                if let assignedStair = room.stairID {
                    #expect(route.targetStairID == assignedStair)
                }
                if let roomPos = room.position {
                    #expect(route.points2D.last == roomPos)
                    #expect(route.points2D.count == route.outdoorPoints2D.count + 1)
                } else {
                    #expect(route.points2D == route.outdoorPoints2D)
                }
                #expect(route.steps.last?.targetNodeID == room.id)
            }
        }
    }

    @Test func multiStairBuildingsSelectShortestAccessibleStaircase() throws {
        let g506 = try #require(CampusCatalog.room(id: "G506"))
        let routeG506 = try #require(DijkstraRouter.shortestRoute(fromGate: "cong-ch", toRoom: g506))
        // Stair 12 sits on the west wing of toaG closest to Cong Hoa gate.
        #expect(routeG506.targetStairID == "12")
        #expect(routeG506.steps.contains { $0.instructionVI.contains("Lầu 5") })
        #expect(routeG506.steps.contains { $0.instructionEN.contains("Floor 5") })

        let a018 = try #require(CampusCatalog.room(id: "A018"))
        let fromNVT = try #require(DijkstraRouter.shortestRoute(fromGate: "cong-nvt", toRoom: a018))
        let fromNTT = try #require(DijkstraRouter.shortestRoute(fromGate: "cong-ntt", toRoom: a018))
        #expect(fromNVT.targetStairID == "04")
        #expect(fromNTT.targetStairID != fromNVT.targetStairID)
    }

    @Test func crossCampusGateOrUnknownNodesReturnNilAndRepeatedRunsAreDeterministic() throws {
        #expect(DijkstraRouter.shortestRoute(fromGate: "cong-ch", toStair: "02", in: .cs1) == nil)
        #expect(DijkstraRouter.shortestRoute(fromGate: "cong-nvt", toStair: "16", in: .cs2) == nil)
        #expect(DijkstraRouter.shortestRoute(fromGate: "missing", toStair: "02", in: .cs1) == nil)

        let a303 = try #require(CampusCatalog.room(id: "A303"))
        let first = try #require(DijkstraRouter.shortestRoute(fromGate: "cong-nvt", toRoom: a303))
        for _ in 0..<10 {
            let repeated = try #require(DijkstraRouter.shortestRoute(fromGate: "cong-nvt", toRoom: a303))
            #expect(repeated == first)
        }
    }
}
