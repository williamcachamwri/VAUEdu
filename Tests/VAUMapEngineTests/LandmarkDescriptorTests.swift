import Foundation
import Testing
@testable import VAUMapEngine

@Suite("Landmark & Elevation Descriptors")
struct LandmarkDescriptorTests {
    @Test func sitePlansUseRouterCoordinatesAndDistinctRoofCodes() {
        for campus in CampusID.allCases {
            let graph = CampusCatalog.walkGraph(for: campus)
            #expect(graph.segments.count == graph.edges.count)
            for (segment, edge) in zip(graph.segments, graph.edges) {
                #expect(segment.start == graph.position(for: edge.from))
                #expect(segment.end == graph.position(for: edge.to))
            }
        }
        let codes = CampusCatalog.buildings(in: .cs2).flatMap(\.labels).map(\.compactText)
        #expect(codes.contains("F100"))
        #expect(codes.contains("H"))
        #expect(codes.contains("R1") && codes.contains("R2"))
    }

    @Test func elevationConstantsMatchSourceGeometry() {
        #expect(MapElevationConstants.floorHeight == 7.0)
        #expect(MapElevationConstants.slabHeight == 6.7)
        #expect(MapElevationConstants.radarGroundHeight == 24.4)
        #expect(MapElevationConstants.radarFloorHeight == 8.9)
        #expect(MapElevationConstants.auditoriumHeight == 18.0)
        #expect(MapElevationConstants.walkingPathElevation == 1.2)
        #expect(abs(MapElevationConstants.radarTotalHeight - 72.34) < 1e-6)
    }

    @Test func wingGateDescriptorProducesValidCanopyMeshAndSeams() {
        let gate = LandmarkDescriptors.wingGate
        let cs1ViewBox = CampusCatalog.campus(.cs1).viewBox

        #expect(gate.gateID == "cong-nvt")
        #expect(gate.campus == .cs1)
        #expect(gate.baselineStart == MapPoint2D(x: 464.0, y: 627.5))
        #expect(gate.baselineEnd == MapPoint2D(x: 541.5, y: 676.0))
        #expect(gate.baselineLength > 90.0)
        #expect(gate.pillar.height == 13.0)
        #expect(gate.plaque.addressLines.count == 2)
        #expect(gate.flag.poleHeight == 30.0)
        #expect(gate.flag.backgroundHex == "#da251d")
        #expect(gate.flag.starHex == "#ffde00")

        let vertices = gate.canopyWorldVertices(in: cs1ViewBox)
        #expect(vertices.count == 6)
        for vertex in vertices {
            #expect(vertex.x.isFinite && vertex.y.isFinite && vertex.z.isFinite)
        }

        #expect(gate.canopy.triangleIndices.count == 8)
        for triangle in gate.canopy.triangleIndices {
            #expect(triangle.count == 3)
            #expect(triangle.allSatisfy { (0..<6).contains($0) })
        }

        // 7 longitudinal + 4 transverse underside panel seams.
        let seams = gate.canopyUndersideSeams(in: cs1ViewBox)
        #expect(seams.count == 11)
    }

    @Test func yak40DescriptorAndParkingStripesMatchCS2Layout() throws {
        let yak = LandmarkDescriptors.yak40
        let cs2ViewBox = CampusCatalog.campus(.cs2).viewBox

        #expect(yak.campus == .cs2)
        #expect(yak.buildingID == "parking")
        #expect(yak.anchor2D == MapPoint2D(x: 381.0, y: 1125.0))
        #expect(yak.scale == 1.25)
        #expect(yak.fuselageLength == 30.0)
        #expect(yak.fuselageRadius == 2.7)
        #expect(yak.landingGear.localMountPoints.count == 3)
        #expect(yak.mainWings.planformPolygon.count == 4)
        #expect(yak.verticalFinProfile.count == 4)

        let anchor3D = yak.worldAnchor(in: cs2ViewBox)
        #expect(anchor3D == MapPoint3D(x: -101.5, y: 0.0, z: 135.0))

        let parking = try #require(CampusCatalog.building(id: "parking"))
        let stripes = Yak40Descriptor.parkingBayStripes(for: parking.blocks[0].polygon)
        #expect(stripes.count == 62)
        for stripe in stripes {
            #expect(abs(stripe.start.y - stripe.end.y) == 30.0)
        }
    }

    @Test func cameraDefaultsAndScenePalettesAreWellFormed() {
        let cs1Box = CampusCatalog.campus(.cs1).viewBox
        let landscapeDistance = CampusCameraDefaults.standard.homeDistance(for: cs1Box, aspectRatio: 1.5)
        let portraitDistance = CampusCameraDefaults.standard.homeDistance(for: cs1Box, aspectRatio: 0.5)
        #expect(landscapeDistance == 690.0 * 1.3)
        #expect(portraitDistance > landscapeDistance)

        #expect(MapScenePalette.daylight.skyTopHex == "#a9c9ee")
        #expect(MapScenePalette.obsidianDark.skyTopHex == "#0b0d10")
        #expect(MapScenePalette.daylight != MapScenePalette.obsidianDark)
    }
}
