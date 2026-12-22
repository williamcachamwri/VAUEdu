import Foundation
import SceneKit
import UIKit
import VAUMapEngine

struct BuildingFloorRecord {
    let blockIndex: Int
    let floorIndex: Int
    let node: SCNNode
    let baseY: Float
    let roofMaterial: SCNMaterial
    let defaultRoofColor: UIColor
    let isAuditorium: Bool
}

final class CampusSceneIndex {
    let campus: CampusID
    let viewBox: MapViewBox
    let rootNode: SCNNode
    let routeContainerNode: SCNNode
    let floorPins = SCNNode()
    let ambientLight: SCNLight
    let sunLight: SCNLight
    let fillLight: SCNLight
    let groundMaterial: SCNMaterial
    let campusPadMaterial: SCNMaterial
    let outlineMaterial: SCNMaterial
    let roadMaterial: SCNMaterial
    let greenZoneMaterial: SCNMaterial
    let stairBaseMaterial: SCNMaterial
    let parapetMaterial: SCNMaterial
    let columnMaterial: SCNMaterial
    let radarBodyMaterial: SCNMaterial
    let radarDomeMaterial: SCNMaterial
    let buildingRecords: [String: [BuildingFloorRecord]]
    let parapetsByBuilding: [String: [SCNNode]]
    let bulkheadsByBuilding: [String: [SCNNode]]
    let radarDomesByBuilding: [String: SCNNode]
    let stairNodesByCode: [String: SCNNode]
    let facadeMaterial: SCNMaterial

    init(
        campus: CampusID,
        viewBox: MapViewBox,
        rootNode: SCNNode,
        routeContainerNode: SCNNode,
        ambientLight: SCNLight,
        sunLight: SCNLight,
        fillLight: SCNLight,
        groundMaterial: SCNMaterial,
        campusPadMaterial: SCNMaterial,
        outlineMaterial: SCNMaterial,
        roadMaterial: SCNMaterial,
        greenZoneMaterial: SCNMaterial,
        stairBaseMaterial: SCNMaterial,
        parapetMaterial: SCNMaterial,
        columnMaterial: SCNMaterial,
        radarBodyMaterial: SCNMaterial,
        radarDomeMaterial: SCNMaterial,
        buildingRecords: [String: [BuildingFloorRecord]],
        parapetsByBuilding: [String: [SCNNode]],
        bulkheadsByBuilding: [String: [SCNNode]],
        radarDomesByBuilding: [String: SCNNode],
        stairNodesByCode: [String: SCNNode],
        facadeMaterial: SCNMaterial
    ) {
        self.campus = campus
        self.viewBox = viewBox
        self.rootNode = rootNode
        rootNode.addChildNode(floorPins)
        self.routeContainerNode = routeContainerNode
        self.ambientLight = ambientLight
        self.sunLight = sunLight
        self.fillLight = fillLight
        self.groundMaterial = groundMaterial
        self.campusPadMaterial = campusPadMaterial
        self.outlineMaterial = outlineMaterial
        self.roadMaterial = roadMaterial
        self.greenZoneMaterial = greenZoneMaterial
        self.stairBaseMaterial = stairBaseMaterial
        self.parapetMaterial = parapetMaterial
        self.columnMaterial = columnMaterial
        self.radarBodyMaterial = radarBodyMaterial
        self.radarDomeMaterial = radarDomeMaterial
        self.buildingRecords = buildingRecords
        self.parapetsByBuilding = parapetsByBuilding
        self.bulkheadsByBuilding = bulkheadsByBuilding
        self.radarDomesByBuilding = radarDomesByBuilding
        self.stairNodesByCode = stairNodesByCode
        self.facadeMaterial = facadeMaterial
    }
}

enum CampusSceneBuilder {
    static func buildScene(
        campus: CampusID,
        palette: MapScenePalette,
        isDark: Bool
    ) -> (scene: SCNScene, index: CampusSceneIndex) {
        let scene = SCNScene()
        let info = CampusCatalog.campus(campus)
        let viewBox = info.viewBox
        let root = SCNNode()
        root.name = "campus-root-\(campus.rawValue)"
        scene.rootNode.addChildNode(root)

        scene.background.contents = makeSkyboxGradientImage(palette: palette)

        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        let ambientNode = SCNNode()
        ambientNode.light = ambientLight
        scene.rootNode.addChildNode(ambientNode)

        let sunLight = SCNLight()
        sunLight.type = .directional
        sunLight.castsShadow = true
        sunLight.shadowMapSize = CGSize(width: 2048, height: 2048)
        sunLight.orthographicScale = CGFloat(viewBox.maxSpan * 0.82)
        sunLight.zFar = CGFloat(viewBox.maxSpan * 2)
        sunLight.shadowRadius = 3.5
        sunLight.shadowSampleCount = 4
        let sunNode = SCNNode()
        sunNode.light = sunLight
        sunNode.position = SCNVector3(240, 420, 260)
        sunNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(sunNode)

        let fillLight = SCNLight()
        fillLight.type = .directional
        let fillNode = SCNNode()
        fillNode.light = fillLight
        fillNode.position = SCNVector3(-220, 260, -240)
        fillNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillNode)

        let groundMat = makeMaterial(hex: palette.groundPlaneHex, roughness: 0.95)
        let padMat = makeMaterial(hex: palette.campusPadHex, roughness: 0.90)
        let outlineMat = makeMaterial(hex: palette.campusOutlineHex, roughness: 0.65)
        let roadMat = makeMaterial(hex: palette.roadHex, roughness: 0.85)
        let greenMat = makeMaterial(hex: palette.greenZoneHex, roughness: 0.88)
        let stairMat = makeMaterial(hex: palette.columnHex, roughness: 0.72)
        let parapetMat = makeMaterial(hex: palette.parapetHex, roughness: 0.78)
        let columnMat = makeMaterial(hex: palette.columnHex, roughness: 0.75)
        let radarBodyMat = makeMaterial(hex: palette.radarBodyHex, roughness: 0.55)
        let radarDomeMat = makeMaterial(hex: palette.radarDomeHex, roughness: 0.35)
        let facadeMat = makeFacadeMaterial(palette: palette, isDark: isDark)

        addTerrainAndGround(
            to: root,
            info: info,
            viewBox: viewBox,
            groundMat: groundMat,
            padMat: padMat,
            outlineMat: outlineMat,
            roadMat: roadMat,
            greenMat: greenMat,
            isDark: isDark
        )

        var buildingRecords: [String: [BuildingFloorRecord]] = [:]
        var parapetsByBuilding: [String: [SCNNode]] = [:]
        var bulkheadsByBuilding: [String: [SCNNode]] = [:]
        var radarDomesByBuilding: [String: SCNNode] = [:]

        for building in CampusCatalog.buildings(in: campus) {
            let built = buildBuildingNode(
                building: building,
                viewBox: viewBox,
                palette: palette,
                facadeMat: facadeMat,
                parapetMat: parapetMat,
                columnMat: columnMat,
                radarBodyMat: radarBodyMat,
                radarDomeMat: radarDomeMat,
                isDark: isDark
            )
            root.addChildNode(built.container)
            buildingRecords[building.id] = built.records
            parapetsByBuilding[building.id] = built.parapets
            if let dome = built.radarDome {
                radarDomesByBuilding[building.id] = dome
            }
        }

        var stairNodesByCode: [String: SCNNode] = [:]
        for stair in CampusCatalog.stairs(in: campus) {
            let built = buildStairNode(
                stair: stair,
                viewBox: viewBox,
                stairMat: stairMat,
                parapetMat: parapetMat,
                palette: palette,
                isDark: isDark
            )
            root.addChildNode(built.container)
            stairNodesByCode[stair.code] = built.container
            if let bulkhead = built.bulkhead {
                bulkheadsByBuilding[stair.buildingID, default: []].append(bulkhead)
            }
        }

        for gate in CampusCatalog.gates(in: campus) {
            root.addChildNode(buildGateMarkerNode(gate: gate, viewBox: viewBox))
        }

        switch campus {
        case .cs1:
            let wingGateNode = CampusLandmarkBuilder.buildWingGate(
                descriptor: LandmarkDescriptors.wingGate,
                viewBox: viewBox
            )
            root.addChildNode(wingGateNode)
        case .cs2:
            let yakNode = CampusLandmarkBuilder.buildYak40(
                descriptor: LandmarkDescriptors.yak40,
                viewBox: viewBox
            )
            root.addChildNode(yakNode)
        }

        let routeContainer = SCNNode()
        routeContainer.name = "walking-route-container"
        root.addChildNode(routeContainer)

        let index = CampusSceneIndex(
            campus: campus,
            viewBox: viewBox,
            rootNode: root,
            routeContainerNode: routeContainer,
            ambientLight: ambientLight,
            sunLight: sunLight,
            fillLight: fillLight,
            groundMaterial: groundMat,
            campusPadMaterial: padMat,
            outlineMaterial: outlineMat,
            roadMaterial: roadMat,
            greenZoneMaterial: greenMat,
            stairBaseMaterial: stairMat,
            parapetMaterial: parapetMat,
            columnMaterial: columnMat,
            radarBodyMaterial: radarBodyMat,
            radarDomeMaterial: radarDomeMat,
            buildingRecords: buildingRecords,
            parapetsByBuilding: parapetsByBuilding,
            bulkheadsByBuilding: bulkheadsByBuilding,
            radarDomesByBuilding: radarDomesByBuilding,
            stairNodesByCode: stairNodesByCode,
            facadeMaterial: facadeMat
        )

        applyPalette(palette, isDark: isDark, to: scene, index: index)
        return (scene, index)
    }

    static func applyPalette(
        _ palette: MapScenePalette,
        isDark: Bool,
        to scene: SCNScene,
        index: CampusSceneIndex
    ) {
        scene.background.contents = makeSkyboxGradientImage(palette: palette)

        index.ambientLight.intensity = isDark ? 420 : 620
        index.ambientLight.color = isDark
            ? UIColor(red: 0.72, green: 0.79, blue: 0.90, alpha: 1.0)
            : UIColor(white: 0.96, alpha: 1.0)

        index.sunLight.intensity = isDark ? 880 : 1050
        index.sunLight.color = isDark
            ? UIColor(red: 0.98, green: 0.92, blue: 0.84, alpha: 1.0)
            : UIColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 1.0)
        index.sunLight.shadowColor = UIColor.black.withAlphaComponent(isDark ? 0.55 : 0.24)

        index.fillLight.intensity = isDark ? 260 : 340
        index.fillLight.color = UIColor(red: 0.68, green: 0.80, blue: 0.98, alpha: 1.0)

        index.groundMaterial.diffuse.contents = uiColor(hex: palette.groundPlaneHex)
        index.campusPadMaterial.diffuse.contents = uiColor(hex: palette.campusPadHex)
        index.outlineMaterial.diffuse.contents = uiColor(hex: palette.campusOutlineHex)
        index.roadMaterial.diffuse.contents = uiColor(hex: palette.roadHex)
        index.greenZoneMaterial.diffuse.contents = uiColor(hex: palette.greenZoneHex)
        index.parapetMaterial.diffuse.contents = uiColor(hex: palette.parapetHex)
        index.columnMaterial.diffuse.contents = uiColor(hex: palette.columnHex)
        index.radarBodyMaterial.diffuse.contents = uiColor(hex: palette.radarBodyHex)
        index.radarDomeMaterial.diffuse.contents = uiColor(hex: palette.radarDomeHex)
        index.facadeMaterial.diffuse.contents = makeFacadeTexture(palette: palette, isDark: isDark)
    }

    static func applyFloorVisibility(
        controller: CampusMapController,
        index: CampusSceneIndex,
        palette: MapScenePalette,
        animated: Bool
    ) {
        let selectedBuildingID = controller.selectedBuilding?.id
        let selectedRoofColor = uiColor(hex: palette.selectedGoldHex)
        let defaultRoofColor = uiColor(hex: palette.buildingRoofHex)
        let defaultTerraceColor = uiColor(hex: palette.buildingTerraceHex)
        let auditoriumColor = uiColor(hex: palette.auditoriumWallHex)

        index.floorPins.childNodes.forEach { $0.removeFromParentNode() }
        let rooms = controller.floorPlanRooms
        if let building = controller.selectedBuilding {
            for room in rooms {
                guard let point = room.position else { continue }
                let auditorium = building.blocks.contains { $0.isAuditorium && $0.contains(point) }
                let slab = auditorium ? MapElevationConstants.auditoriumHeight
                    : building.floorElevation(for: room.floor) + MapElevationConstants.slabHeight
                let position = index.viewBox.worldPosition(for: point, elevation: slab + 7)
                let selected = controller.selection?.id == room.id
                let pin = makeBillboardLabelNode(text: room.code, background: uiColor(hex: selected ? "#0657ba" : "#143555"),
                                                 foreground: .white, fontSize: 24, worldHeight: selected ? 12 : 9)
                pin.position = SCNVector3(Float(position.x), Float(position.y), Float(position.z))
                pin.name = "entity:room:\(room.id)"
                index.floorPins.addChildNode(pin)
            }
        }

        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.35 : 0.0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        for building in CampusCatalog.buildings(in: index.campus) {
            let vis = controller.visibleFloors(for: building)
            let isSelected = building.id == selectedBuildingID
            let records = index.buildingRecords[building.id] ?? []
            let group = index.rootNode.childNode(withName: "entity:building:\(building.id)", recursively: false)
            for badge in group?.childNodes ?? [] where badge.name == "roof-code" {
                badge.isHidden = isSelected && !rooms.isEmpty
            }

            for record in records {
                if record.isAuditorium {
                    record.node.opacity = CGFloat(vis.auditoriumOpacity)
                    let highlight = isSelected
                        && (vis.highlightedBlockIndices.isEmpty || vis.highlightedBlockIndices.contains(record.blockIndex))
                    record.roofMaterial.diffuse.contents = highlight ? selectedRoofColor : auditoriumColor
                    continue
                }

                let isHidden = vis.hiddenFloors.contains(record.floorIndex)
                record.node.opacity = isHidden ? 0.0 : 1.0
                record.node.position.y = isHidden ? (record.baseY + 20.0) : record.baseY

                let isHighlightedFloor: Bool
                if let targetFloor = vis.highlightedFloor {
                    isHighlightedFloor = record.floorIndex == targetFloor
                        && (vis.highlightedBlockIndices.isEmpty || vis.highlightedBlockIndices.contains(record.blockIndex))
                } else {
                    isHighlightedFloor = isSelected
                }

                if isHighlightedFloor {
                    record.roofMaterial.diffuse.contents = selectedRoofColor
                } else if record.floorIndex == building.maxFloorIndex, building.blocks.contains(where: \.hasTerrace) {
                    record.roofMaterial.diffuse.contents = defaultTerraceColor
                } else if building.isRadar {
                    record.roofMaterial.diffuse.contents = uiColor(hex: palette.radarBodyHex)
                } else {
                    record.roofMaterial.diffuse.contents = defaultRoofColor
                }
            }

            for parapet in index.parapetsByBuilding[building.id] ?? [] {
                parapet.opacity = vis.showParapets ? 1.0 : 0.0
            }

            for bulkhead in index.bulkheadsByBuilding[building.id] ?? [] {
                bulkhead.opacity = vis.showStairBulkheads ? 1.0 : 0.0
            }

            if let dome = index.radarDomesByBuilding[building.id] {
                dome.opacity = CGFloat(vis.radarDomeOpacity)
            }
        }

        SCNTransaction.commit()
    }

    private static func addTerrainAndGround(
        to root: SCNNode,
        info: CampusInfo,
        viewBox: MapViewBox,
        groundMat: SCNMaterial,
        padMat: SCNMaterial,
        outlineMat: SCNMaterial,
        roadMat: SCNMaterial,
        greenMat: SCNMaterial,
        isDark: Bool
    ) {
        let groundPlane = SCNPlane(width: 2800, height: 2800)
        groundPlane.materials = [groundMat]
        let groundNode = SCNNode(geometry: groundPlane)
        groundNode.eulerAngles.x = -.pi / 2
        groundNode.position = SCNVector3(0, -0.35, 0)
        root.addChildNode(groundNode)

        if let padNode = makeExtrudedPolygonNode(
            polygon: info.boundary,
            viewBox: viewBox,
            baseElevation: -0.25,
            depth: 0.25,
            topMaterial: padMat,
            sideMaterial: outlineMat
        ) {
            root.addChildNode(padNode)
        }

        if !info.internalRoadPolygon.isEmpty,
           let roadNode = makeExtrudedPolygonNode(
               polygon: info.internalRoadPolygon,
               viewBox: viewBox,
               baseElevation: 0.02,
               depth: 0.14,
               topMaterial: roadMat,
               sideMaterial: roadMat
           )
        {
            root.addChildNode(roadNode)
        }

        // Keep the ground network below the active route and merge its static pieces.
        let paving = SCNNode()
        let pathMaterial = makeMaterial(hex: isDark ? "#465868" : "#fdfcf7", roughness: 0.95)
        for segment in CampusCatalog.walkGraph(for: info.id).segments {
            paving.addChildNode(makeFlatStrip(from: segment.start, to: segment.end, viewBox: viewBox,
                                              elevation: 0.23, width: 8, material: pathMaterial))
        }
        let walks = paving.flattenedClone()
        walks.name = "walkways"
        walks.castsShadow = false
        root.addChildNode(walks)

        let courtLineMat = makeMaterial(
            color: UIColor.white.withAlphaComponent(isDark ? 0.55 : 0.85),
            roughness: 0.6
        )
        for zone in info.greenZones {
            if let zoneNode = makeExtrudedPolygonNode(
                polygon: zone.polygon,
                viewBox: viewBox,
                baseElevation: 0.05,
                depth: 0.2,
                topMaterial: greenMat,
                sideMaterial: greenMat
            ) {
                root.addChildNode(zoneNode)
            }
            if zone.isCourt {
                let perimeter = zip(zone.courtBoundary, zone.courtBoundary.dropFirst() + zone.courtBoundary.prefix(1))
                    .map { MapLineSegment2D(start: $0, end: $1) }
                for segment in zone.courtLines + perimeter {
                    let lineNode = makeFlatStrip(
                        from: segment.start,
                        to: segment.end,
                        viewBox: viewBox,
                        elevation: 0.30,
                        width: 0.8,
                        material: courtLineMat
                    )
                    root.addChildNode(lineNode)
                }
            }
        }

        let trunkMat = makeMaterial(hex: "#5b4432", roughness: 0.92)
        let canopyMat = makeMaterial(
            hex: isDark ? "#285145" : "#38715b",
            roughness: 0.85
        )
        let grove = SCNNode()
        for (index, tree) in info.trees.enumerated() {
            let world = viewBox.worldPosition(for: tree.position, elevation: 0)
            let treeNode = SCNNode()
            treeNode.position = SCNVector3(Float(world.x), 0, Float(world.z))

            let scaledRadius = max(3.5, CGFloat(tree.radius * 0.34))
            let trunkHeight = scaledRadius * 0.95
            let trunk = SCNCylinder(radius: max(0.7, scaledRadius * 0.14), height: trunkHeight)
            trunk.radialSegmentCount = 8
            trunk.materials = [trunkMat]
            let trunkNode = SCNNode(geometry: trunk)
            trunkNode.position = SCNVector3(0, Float(trunkHeight * 0.5), 0)
            treeNode.addChildNode(trunkNode)

            let crown = SCNSphere(radius: scaledRadius)
            crown.segmentCount = 16
            crown.materials = [canopyMat]
            let crownNode = SCNNode(geometry: crown)
            crownNode.scale = SCNVector3(1.0, 0.78, 1.0)
            crownNode.position = SCNVector3(0, Float(trunkHeight + scaledRadius * 0.55), 0)
            treeNode.addChildNode(crownNode)

            // Offset lobes create a sunlit, asymmetric crown from every camera angle.
            let lobe = SCNSphere(radius: scaledRadius * 0.72)
            lobe.segmentCount = 10
            lobe.isGeodesic = true
            lobe.materials = [greenMat]
            for part in 0..<3 {
                let angle = Double(index) * 2.4 + Double(part) * 2.094
                let limb = SCNNode(geometry: lobe)
                limb.position = SCNVector3(Float(cos(angle) * scaledRadius * 0.42),
                                           Float(trunkHeight + scaledRadius * (part == 0 ? 1.06 : 0.73)),
                                           Float(sin(angle) * scaledRadius * 0.42))
                treeNode.addChildNode(limb)
            }
            grove.addChildNode(treeNode)
        }
        root.addChildNode(grove.flattenedClone())
    }

    private struct BuiltBuilding {
        let container: SCNNode
        let records: [BuildingFloorRecord]
        let parapets: [SCNNode]
        let radarDome: SCNNode?
    }

    private static func buildBuildingNode(
        building: CampusBuilding,
        viewBox: MapViewBox,
        palette: MapScenePalette,
        facadeMat: SCNMaterial,
        parapetMat: SCNMaterial,
        columnMat: SCNMaterial,
        radarBodyMat: SCNMaterial,
        radarDomeMat: SCNMaterial,
        isDark: Bool
    ) -> BuiltBuilding {
        let container = SCNNode()
        container.name = "entity:building:\(building.id)"

        var records: [BuildingFloorRecord] = []
        var parapets: [SCNNode] = []
        var radarDomeNode: SCNNode?

        if let radar = building.radarSpec {
            let builtRadar = buildRadarTower(
                building: building,
                spec: radar,
                viewBox: viewBox,
                bodyMat: radarBodyMat,
                domeMat: radarDomeMat,
                columnMat: columnMat,
                facadeMat: facadeMat
            )
            container.addChildNode(builtRadar.container)
            records.append(contentsOf: builtRadar.records)
            radarDomeNode = builtRadar.domeNode
        } else {
            let fh = MapElevationConstants.floorHeight
            let slabH = MapElevationConstants.slabHeight

            for (blockIndex, block) in building.allBlocks.enumerated() {
                if block.isParking {
                    let parkingMat = makeMaterial(
                        hex: isDark ? "#1e242e" : "#cfd7e3",
                        roughness: 0.90
                    )
                    if let pad = makeExtrudedPolygonNode(
                        polygon: block.polygon,
                        viewBox: viewBox,
                        baseElevation: MapElevationConstants.parkingSlabElevation,
                        depth: MapElevationConstants.parkingSlabThickness,
                        topMaterial: parkingMat,
                        sideMaterial: columnMat
                    ) {
                        container.addChildNode(pad)
                    }
                    let stripeMat = makeMaterial(
                        color: UIColor.white.withAlphaComponent(isDark ? 0.35 : 0.78),
                        roughness: 0.8
                    )
                    for stripe in Yak40Descriptor.parkingBayStripes(for: block.polygon) {
                        container.addChildNode(
                            makeFlatStrip(
                                from: stripe.start,
                                to: stripe.end,
                                viewBox: viewBox,
                                elevation: MapElevationConstants.parkingStripeElevation,
                                width: 0.6,
                                material: stripeMat
                            )
                        )
                    }
                    continue
                }

                if block.isAuditorium {
                    let audMat = makeMaterial(hex: palette.auditoriumWallHex, roughness: 0.55)
                    if let audNode = makeExtrudedPolygonNode(
                        polygon: block.polygon,
                        viewBox: viewBox,
                        baseElevation: 0.0,
                        depth: MapElevationConstants.auditoriumHeight,
                        topMaterial: audMat,
                        sideMaterial: facadeMat
                    ) {
                        container.addChildNode(audNode)
                        records.append(
                            BuildingFloorRecord(
                                blockIndex: blockIndex,
                                floorIndex: 0,
                                node: audNode,
                                baseY: audNode.position.y,
                                roofMaterial: audMat,
                                defaultRoofColor: uiColor(hex: palette.auditoriumWallHex),
                                isAuditorium: true
                            )
                        )
                    }
                    continue
                }

                // Support columns for stilted/recessed ground blocks.
                let colPoints = block.columns + block.autoGeneratedColumnPositions()
                if !colPoints.isEmpty {
                    let colHeight = Double(max(1, block.baseFloor)) * fh
                    for point in colPoints {
                        let world = viewBox.worldPosition(for: point, elevation: colHeight * 0.5)
                        let colGeom = SCNBox(width: 1.8, height: CGFloat(colHeight), length: 1.8, chamferRadius: 0.15)
                        colGeom.materials = [columnMat]
                        let colNode = SCNNode(geometry: colGeom)
                        colNode.position = SCNVector3(Float(world.x), Float(world.y), Float(world.z))
                        container.addChildNode(colNode)
                    }
                }

                if let arch = block.barrelArch {
                    let archNode = buildBarrelArchNode(arch: arch, viewBox: viewBox, material: parapetMat)
                    container.addChildNode(archNode)
                }

                guard block.floorCount > 0 else { continue }
                for floorIndex in block.baseFloor..<block.floorCount {
                    let polygon = (floorIndex == 0 ? block.recessedGroundPolygon : nil) ?? block.polygon
                    let isTopFloor = floorIndex == block.floorCount - 1
                    let defaultHex = (isTopFloor && block.hasTerrace)
                        ? palette.buildingTerraceHex
                        : palette.buildingRoofHex
                    let roofColor = uiColor(hex: defaultHex)
                    let roofMat = makeMaterial(color: roofColor, roughness: 0.55)

                    let baseElevation = Double(floorIndex) * fh
                    if let floorNode = makeExtrudedPolygonNode(
                        polygon: polygon,
                        viewBox: viewBox,
                        baseElevation: baseElevation,
                        depth: slabH,
                        topMaterial: roofMat,
                        sideMaterial: columnMat
                    ) {
                        if let facade = windowBands(polygon: polygon, viewBox: viewBox, height: slabH, material: facadeMat) {
                            floorNode.addChildNode(facade)
                        }
                        container.addChildNode(floorNode)
                        records.append(
                            BuildingFloorRecord(
                                blockIndex: blockIndex,
                                floorIndex: floorIndex,
                                node: floorNode,
                                baseY: floorNode.position.y,
                                roofMaterial: roofMat,
                                defaultRoofColor: roofColor,
                                isAuditorium: false
                            )
                        )
                    }
                }

                if block.hasTerrace {
                    let roofTop = Double(block.floorCount) * fh
                    let parapetNode = buildParapetRing(
                        polygon: block.polygon,
                        viewBox: viewBox,
                        baseElevation: roofTop,
                        height: MapElevationConstants.terraceParapetHeight,
                        thickness: MapElevationConstants.terraceParapetThickness,
                        material: parapetMat
                    )
                    container.addChildNode(parapetNode)
                    parapets.append(parapetNode)
                }
            }
        }

        // Crisp rooftop building code badge.
        for label in building.labels {
            let topY = building.roofElevation(at: label.position) + 12
            let world = viewBox.worldPosition(for: label.position, elevation: topY)
            let badgeNode = makeBillboardLabelNode(
                text: label.compactText,
                background: isDark
                    ? UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 0.90)
                    : UIColor(red: 0.06, green: 0.14, blue: 0.27, alpha: 0.90),
                foreground: .white,
                fontSize: label.isProminent ? 28 : 22,
                worldHeight: label.isProminent ? 22 : 19
            )
            badgeNode.name = "roof-code"
            badgeNode.position = SCNVector3(Float(world.x), Float(world.y), Float(world.z))
            container.addChildNode(badgeNode)
        }

        return BuiltBuilding(
            container: container,
            records: records,
            parapets: parapets,
            radarDome: radarDomeNode
        )
    }

    private static func buildRadarTower(
        building: CampusBuilding,
        spec: RadarTowerSpec,
        viewBox: MapViewBox,
        bodyMat: SCNMaterial,
        domeMat: SCNMaterial,
        columnMat: SCNMaterial,
        facadeMat: SCNMaterial
    ) -> (container: SCNNode, records: [BuildingFloorRecord], domeNode: SCNNode) {
        let towerNode = SCNNode()
        let centerWorld = viewBox.worldPosition(for: spec.center, elevation: 0)
        towerNode.position = SCNVector3(Float(centerWorld.x), 0, Float(centerWorld.z))

        var records: [BuildingFloorRecord] = []

        // Ground stilt columns + central elevator core + ring beams.
        let groundNode = SCNNode()
        let core = SCNCylinder(
            radius: CGFloat(spec.bodyRadius * spec.coreRadiusRatio),
            height: CGFloat(spec.groundHeight)
        )
        core.materials = [columnMat]
        let coreNode = SCNNode(geometry: core)
        coreNode.position = SCNVector3(0, Float(spec.groundHeight * 0.5), 0)
        groundNode.addChildNode(coreNode)

        let orbit = spec.bodyRadius * spec.columnOrbitRatio
        for index in 0..<spec.columnCount {
            let angle = (Double(index) / Double(spec.columnCount)) * 2.0 * .pi
            let pillar = SCNBox(
                width: CGFloat(spec.columnWidth),
                height: CGFloat(spec.groundHeight),
                length: CGFloat(spec.columnWidth),
                chamferRadius: 0.15
            )
            pillar.materials = [columnMat]
            let pillarNode = SCNNode(geometry: pillar)
            pillarNode.position = SCNVector3(
                Float(cos(angle) * orbit),
                Float(spec.groundHeight * 0.5),
                Float(sin(angle) * orbit)
            )
            groundNode.addChildNode(pillarNode)
        }

        for beamHeight in spec.ringBeamHeights {
            let torus = SCNTorus(ringRadius: CGFloat(orbit), pipeRadius: 0.9)
            torus.materials = [columnMat]
            let beamNode = SCNNode(geometry: torus)
            beamNode.position = SCNVector3(0, Float(beamHeight), 0)
            groundNode.addChildNode(beamNode)
        }

        let groundRoofMat = bodyMat.copy() as! SCNMaterial
        let plinth = SCNCylinder(radius: CGFloat(spec.bodyRadius * 1.04), height: 1.2)
        plinth.materials = [groundRoofMat]
        let plinthNode = SCNNode(geometry: plinth)
        plinthNode.position = SCNVector3(0, 0.6, 0)
        groundNode.addChildNode(plinthNode)
        towerNode.addChildNode(groundNode)

        records.append(
            BuildingFloorRecord(
                blockIndex: 0,
                floorIndex: 0,
                node: groundNode,
                baseY: groundNode.position.y,
                roofMaterial: groundRoofMat,
                defaultRoofColor: (bodyMat.diffuse.contents as? UIColor) ?? .lightGray,
                isAuditorium: false
            )
        )

        // Two circular upper floors.
        for upper in 0..<spec.upperFloorCount {
            let floorIndex = upper + 1
            let baseY = spec.groundHeight + Double(upper) * spec.floorHeight
            let slabHeight = spec.floorHeight - 0.35
            let capMat = bodyMat.copy() as! SCNMaterial
            let cylinder = SCNCylinder(radius: CGFloat(spec.bodyRadius), height: CGFloat(slabHeight))
            cylinder.radialSegmentCount = 32
            cylinder.materials = [facadeMat, capMat, capMat]

            let floorNode = SCNNode(geometry: cylinder)
            floorNode.position = SCNVector3(0, Float(baseY + slabHeight * 0.5), 0)
            towerNode.addChildNode(floorNode)

            records.append(
                BuildingFloorRecord(
                    blockIndex: 0,
                    floorIndex: floorIndex,
                    node: floorNode,
                    baseY: floorNode.position.y,
                    roofMaterial: capMat,
                    defaultRoofColor: (bodyMat.diffuse.contents as? UIColor) ?? .lightGray,
                    isAuditorium: false
                )
            )
        }

        // Iconic spherical radome crown.
        let domeSphere = SCNSphere(radius: CGFloat(spec.domeRadius))
        domeSphere.isGeodesic = true
        domeSphere.segmentCount = 24
        domeSphere.materials = [domeMat]
        let domeNode = SCNNode(geometry: domeSphere)
        domeNode.position = SCNVector3(0, Float(spec.topFloorElevation + spec.domeRadius * 0.37), 0)
        towerNode.addChildNode(domeNode)

        let collar = SCNTorus(ringRadius: CGFloat(spec.domeRadius * 0.95), pipeRadius: 0.65)
        collar.materials = [columnMat]
        let rim = SCNNode(geometry: collar)
        rim.position.y = -Float(spec.domeRadius * 0.34)
        domeNode.addChildNode(rim)

        return (towerNode, records, domeNode)
    }

    private static func buildBarrelArchNode(
        arch: BuildingArchSpec,
        viewBox: MapViewBox,
        material: SCNMaterial
    ) -> SCNNode {
        let radius = max(1.0, arch.spanWidth * 0.5)
        let cylinder = SCNCylinder(radius: CGFloat(radius), height: CGFloat(arch.depth))
        cylinder.radialSegmentCount = 24
        let archMat = material.copy() as! SCNMaterial
        archMat.isDoubleSided = true
        cylinder.materials = [archMat]

        let node = SCNNode(geometry: cylinder)
        let center = viewBox.worldPosition(for: arch.center2D, elevation: arch.springHeight)
        node.position = SCNVector3(Float(center.x), Float(center.y), Float(center.z))
        node.eulerAngles = SCNVector3(Float.pi / 2, Float(arch.yawRadians), 0)
        return node
    }

    private static func buildParapetRing(
        polygon: [MapPoint2D],
        viewBox: MapViewBox,
        baseElevation: Double,
        height: Double,
        thickness: Double,
        material: SCNMaterial
    ) -> SCNNode {
        let ringNode = SCNNode()
        guard polygon.count >= 3 else { return ringNode }
        for index in polygon.indices {
            let start = polygon[index]
            let end = polygon[(index + 1) % polygon.count]
            let length = start.distance(to: end)
            guard length > 0.2 else { continue }

            let mid = MapPoint2D(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5)
            let world = viewBox.worldPosition(for: mid, elevation: baseElevation + height * 0.5)
            let box = SCNBox(
                width: CGFloat(length),
                height: CGFloat(height),
                length: CGFloat(thickness),
                chamferRadius: 0.1
            )
            box.materials = [material]
            let wallNode = SCNNode(geometry: box)
            wallNode.position = SCNVector3(Float(world.x), Float(world.y), Float(world.z))
            wallNode.eulerAngles.y = Float(-atan2(end.y - start.y, end.x - start.x))
            ringNode.addChildNode(wallNode)
        }
        return ringNode
    }

    private static func buildStairNode(
        stair: CampusStaircase,
        viewBox: MapViewBox,
        stairMat: SCNMaterial,
        parapetMat: SCNMaterial,
        palette: MapScenePalette,
        isDark: Bool
    ) -> (container: SCNNode, bulkhead: SCNNode?) {
        let container = SCNNode()
        container.name = "entity:stair:\(stair.id)"

        let world = viewBox.worldPosition(for: stair.effectivePosition, elevation: 0)
        container.position = SCNVector3(Float(world.x), 0, Float(world.z))
        container.eulerAngles.y = Float(-stair.shaft.rotationDegrees * .pi / 180.0)

        let totalHeight = max(3.5, stair.shaft.topElevation - stair.shaft.baseElevation)
        let shaftBox = SCNBox(
            width: CGFloat(stair.shaft.width),
            height: CGFloat(totalHeight),
            length: CGFloat(stair.shaft.depth),
            chamferRadius: 0.2
        )
        let translucentShaft = stairMat.copy() as! SCNMaterial
        translucentShaft.transparency = stair.shaft.isIndoor ? 0.55 : 0.78
        shaftBox.materials = [translucentShaft]
        let shaftNode = SCNNode(geometry: shaftBox)
        shaftNode.position = SCNVector3(0, Float(stair.shaft.baseElevation + totalHeight * 0.5), 0)
        container.addChildNode(shaftNode)

        // Internal stepped stair flights for geometric fidelity when floors peel back.
        let stepCount = max(4, stair.shaft.flightCount * 3)
        let stepRise = totalHeight / Double(stepCount)
        let stepMat = makeMaterial(hex: isDark ? "#5d687d" : "#9aa6b8", roughness: 0.7)
        for index in 0..<stepCount {
            let tread = SCNBox(
                width: CGFloat(stair.shaft.width * 0.72),
                height: CGFloat(max(0.45, stepRise * 0.45)),
                length: CGFloat(stair.shaft.depth * 0.34),
                chamferRadius: 0.05
            )
            tread.materials = [stepMat]
            let treadNode = SCNNode(geometry: tread)
            let progress = Double(index) / Double(max(1, stepCount - 1))
            let zSign: Double = (index % 2 == 0) ? -1.0 : 1.0
            treadNode.position = SCNVector3(
                Float((progress - 0.5) * stair.shaft.width * 0.2),
                Float(stair.shaft.baseElevation + (Double(index) + 0.5) * stepRise),
                Float(zSign * stair.shaft.depth * 0.2)
            )
            container.addChildNode(treadNode)
        }

        var bulkheadNode: SCNNode?
        if stair.shaft.hasRooftopBulkhead {
            let capHeight = MapElevationConstants.stairBulkheadHeight
            let cap = SCNBox(
                width: CGFloat(stair.shaft.width + 0.8),
                height: CGFloat(capHeight),
                length: CGFloat(stair.shaft.depth + 0.8),
                chamferRadius: 0.2
            )
            cap.materials = [parapetMat]
            let node = SCNNode(geometry: cap)
            node.position = SCNVector3(0, Float(stair.shaft.topElevation + capHeight * 0.5), 0)
            container.addChildNode(node)
            bulkheadNode = node
        } else if stair.shaft.hasOutdoorCanopy {
            let canopyY = stair.shaft.topElevation + MapElevationConstants.stairOutdoorCanopyClearance
            let roof = SCNBox(
                width: CGFloat(stair.shaft.width + 1.6),
                height: 0.65,
                length: CGFloat(stair.shaft.depth + 1.6),
                chamferRadius: 0.1
            )
            roof.materials = [parapetMat]
            let node = SCNNode(geometry: roof)
            node.position = SCNVector3(0, Float(canopyY), 0)
            container.addChildNode(node)
            bulkheadNode = node
        }

        let badge = makeBillboardLabelNode(
            text: stair.code,
            background: uiColor(hex: palette.walkingRouteHex),
            foreground: .white,
            fontSize: 26,
            worldHeight: 6.8
        )
        badge.position = SCNVector3(0, Float(stair.shaft.topElevation + 8.5), 0)
        container.addChildNode(badge)

        return (container, bulkheadNode)
    }

    private static func buildGateMarkerNode(
        gate: CampusGate,
        viewBox: MapViewBox
    ) -> SCNNode {
        let container = SCNNode()
        container.name = "entity:gate:\(gate.id)"
        let world = viewBox.worldPosition(for: gate.position, elevation: 0)
        container.position = SCNVector3(Float(world.x), 0, Float(world.z))

        let pinBase = SCNCylinder(radius: 4.0, height: 1.0)
        pinBase.materials = [makeMaterial(hex: "#34c77b", roughness: 0.45)]
        let baseNode = SCNNode(geometry: pinBase)
        baseNode.position = SCNVector3(0, 0.5, 0)
        container.addChildNode(baseNode)

        let badge = makeBillboardLabelNode(
            text: gate.pinCode,
            background: UIColor(red: 0.16, green: 0.68, blue: 0.43, alpha: 0.96),
            foreground: .white,
            fontSize: 28,
            worldHeight: 14
        )
        badge.position = SCNVector3(0, 22.0, 0)
        container.addChildNode(badge)
        return container
    }

    static func makeExtrudedPolygonNode(
        polygon: [MapPoint2D],
        viewBox: MapViewBox,
        baseElevation: Double,
        depth: Double,
        topMaterial: SCNMaterial,
        sideMaterial: SCNMaterial
    ) -> SCNNode? {
        guard polygon.count >= 3 else { return nil }
        let path = UIBezierPath()
        for (index, point) in polygon.enumerated() {
            let world = viewBox.worldPosition(for: point)
            // Negate Z so rotating eulerAngles.x = -.pi / 2 lands local +Y on world +Z.
            let cgPoint = CGPoint(x: world.x, y: -world.z)
            if index == 0 {
                path.move(to: cgPoint)
            } else {
                path.addLine(to: cgPoint)
            }
        }
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: CGFloat(depth))
        shape.chamferRadius = depth >= 1.5 ? 0.12 : 0.0
        shape.materials = [topMaterial, topMaterial, sideMaterial, topMaterial, topMaterial]

        let node = SCNNode(geometry: shape)
        node.eulerAngles.x = -.pi / 2
        node.position = SCNVector3(0, Float(baseElevation + depth * 0.5), 0)
        return node
    }

    static func makeFlatStrip(
        from start: MapPoint2D,
        to end: MapPoint2D,
        viewBox: MapViewBox,
        elevation: Double,
        width: Double,
        material: SCNMaterial
    ) -> SCNNode {
        let length = max(0.1, start.distance(to: end))
        let mid = MapPoint2D(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5)
        let world = viewBox.worldPosition(for: mid, elevation: elevation)
        let box = SCNBox(width: CGFloat(length), height: 0.18, length: CGFloat(width), chamferRadius: 0)
        box.materials = [material]
        let node = SCNNode(geometry: box)
        node.position = SCNVector3(Float(world.x), Float(world.y), Float(world.z))
        node.eulerAngles.y = Float(-atan2(end.y - start.y, end.x - start.x))
        return node
    }

    static func makeBillboardLabelNode(
        text: String,
        background: UIColor,
        foreground: UIColor,
        fontSize: CGFloat,
        worldHeight: CGFloat
    ) -> SCNNode {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: foreground,
        ]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let padX: CGFloat = 18
        let padY: CGFloat = 10
        let canvasSize = CGSize(
            width: max(48, ceil(textSize.width) + padX * 2),
            height: max(36, ceil(textSize.height) + padY * 2)
        )

        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        let image = renderer.image { _ in
            let rect = CGRect(origin: .zero, size: canvasSize)
            let pill = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: canvasSize.height * 0.5)
            background.setFill()
            pill.fill()
            UIColor.white.withAlphaComponent(0.28).setStroke()
            pill.lineWidth = 2
            pill.stroke()

            let drawOrigin = CGPoint(
                x: (canvasSize.width - textSize.width) * 0.5,
                y: (canvasSize.height - textSize.height) * 0.5
            )
            (text as NSString).draw(at: drawOrigin, withAttributes: attributes)
        }

        let aspect = canvasSize.width / max(1, canvasSize.height)
        let plane = SCNPlane(width: worldHeight * aspect, height: worldHeight)
        let mat = SCNMaterial()
        mat.diffuse.contents = image
        mat.lightingModel = .constant
        mat.isDoubleSided = true
        plane.materials = [mat]

        let node = SCNNode(geometry: plane)
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        node.constraints = [billboard]
        return node
    }

    static func makeMaterial(hex: String, roughness: CGFloat = 0.7) -> SCNMaterial {
        makeMaterial(color: uiColor(hex: hex), roughness: roughness)
    }

    static func makeMaterial(color: UIColor, roughness: CGFloat = 0.7) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = roughness
        material.metalness.contents = 0.06
        return material
    }

    static func uiColor(hex: String, alpha: CGFloat = 1.0) -> UIColor {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard let rgb = UInt32(cleaned, radix: 16) else {
            return .gray
        }
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: alpha)
    }

    private static func makeFacadeMaterial(palette: MapScenePalette, isDark: Bool) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = makeFacadeTexture(palette: palette, isDark: isDark)
        mat.diffuse.wrapS = .repeat
        mat.diffuse.wrapT = .repeat
        mat.isDoubleSided = true
        mat.roughness.contents = isDark ? 0.58 : 0.65
        mat.metalness.contents = 0.12
        return mat
    }

    // SCNShape normalizes its side UVs. Give each edge an integer number of bays
    // instead so a long classroom block and a short return share a window pitch.
    private static let baysPerTile = 16
    private static func windowBands(polygon: [MapPoint2D], viewBox: MapViewBox,
                                    height: Double, material: SCNMaterial) -> SCNNode? {
        let edges = zip(polygon, polygon.dropFirst() + polygon.prefix(1))
        let winding = edges.reduce(0.0) { $0 + $1.0.x * $1.1.y - $1.0.y * $1.1.x } > 0 ? 1.0 : -1.0
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uv: [CGPoint] = []
        var indices: [Int32] = []
        let half = Float(height / 2 - 0.17)
        for (a, b) in edges {
            let length = a.distance(to: b)
            guard length >= 6 else { continue }
            let nx = winding * (b.y - a.y) / length
            let nz = winding * (a.x - b.x) / length
            let repeats = max(1, (length / 9).rounded()) / Double(baysPerTile)
            let base = Int32(vertices.count)
            for (point, u) in [(a, 0.0), (b, repeats)] {
                let world = viewBox.worldPosition(for: point)
                // Geometry is attached to the slab before its -90 degree X rotation.
                let x = Float(world.x + nx * 0.16)
                let y = -Float(world.z + nz * 0.16)
                vertices += [SCNVector3(x, y, -half), SCNVector3(x, y, half)]
                uv += [CGPoint(x: u, y: 1), CGPoint(x: u, y: 0)]
                normals += Array(repeating: SCNVector3(Float(nx), -Float(nz), 0), count: 2)
            }
            let order: [Int32] = winding > 0 ? [0, 1, 2, 2, 1, 3] : [0, 2, 1, 2, 3, 1]
            indices += order.map { base + $0 }
        }
        guard !vertices.isEmpty else { return nil }
        let geometry = SCNGeometry(sources: [.init(vertices: vertices), .init(normals: normals),
                                             .init(textureCoordinates: uv)],
                                   elements: [.init(indices: indices, primitiveType: .triangles)])
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        return node
    }

    private static func makeFacadeTexture(palette: MapScenePalette, isDark: Bool) -> UIImage {
        let size = CGSize(width: CGFloat(baysPerTile) * 64, height: 56)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            uiColor(hex: palette.buildingWallHex).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let frame = uiColor(hex: isDark ? "#1b2b3c" : "#547689")
            frame.setFill()
            ctx.fill(CGRect(x: 0, y: 49, width: size.width, height: 4))
            for bay in 0..<baysPerTile {
                let x = CGFloat(bay) * 64
                let warm = isDark && [1, 5, 6, 11, 14].contains(bay)
                frame.setFill()
                ctx.fill(CGRect(x: x+6, y: 8, width: 52, height: 34))
                uiColor(hex: warm ? "#ffd796" : isDark ? "#49708f" : "#8fb6c9").setFill()
                for pane in 0..<3 {
                    ctx.fill(CGRect(x: x+9+CGFloat(pane)*16, y: 10, width: 14, height: 28))
                }
                UIColor.black.withAlphaComponent(0.22).setFill()
                ctx.fill(CGRect(x: x+5, y: 8, width: 54, height: 7))
                UIColor.white.withAlphaComponent(0.65).setFill()
                ctx.fill(CGRect(x: x+3, y: 41, width: 58, height: 2))
            }
        }
    }

    private static func makeSkyboxGradientImage(palette: MapScenePalette) -> UIImage {
        let size = CGSize(width: 32, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let top = uiColor(hex: palette.skyTopHex).cgColor
            let horizon = uiColor(hex: palette.skyHorizonHex).cgColor
            let colors = [top, horizon] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0.0, 1.0]
            ) {
                ctx.cgContext.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }
        }
    }
}
