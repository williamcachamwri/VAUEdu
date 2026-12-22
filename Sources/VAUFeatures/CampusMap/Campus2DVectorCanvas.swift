import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUMapEngine

public struct Campus2DVectorCanvas: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var controller: CampusMapController

    @State private var committedScale: CGFloat = 1.0
    @State private var liveMagnification: CGFloat = 1.0
    @State private var zoomAnchor: UnitPoint = .center
    @State private var committedOffset: CGSize = .zero
    @State private var liveDragOffset: CGSize = .zero

    public init(controller: CampusMapController) {
        self.controller = controller
    }

    public var body: some View {
        let mapPalette: MapScenePalette = palette.isDark ? .obsidianDark : .daylight
        let campusInfo = controller.currentCampusInfo
        let paths = CampusCatalog.walkGraph(for: campusInfo.id).segments
        let buildings = controller.currentBuildings
        let stairs = controller.currentStairs
        let gates = controller.currentGates
        let wcs = controller.currentWCs
        let rooms = controller.floorPlanRooms
        let route = controller.activeRoute
        let selection = controller.selection
        let highlightedStairID = controller.highlightedStairID
        let categoryFilters = controller.categoryFilters
        let activeFloor = controller.activeFloorLevel
        let selectedBuildingID = controller.selectedBuilding?.id

        let totalScale = clampedScale(committedScale * liveMagnification)
        GeometryReader { proxy in
            let viewportSize = proxy.size
            let zoomed = anchoredOffset(anchor: zoomAnchor, size: viewportSize, scale: totalScale)
            let totalOffset = CGSize(width: zoomed.width + liveDragOffset.width,
                                     height: zoomed.height + liveDragOffset.height)
            let transform = MapViewportTransform(
                viewBox: campusInfo.viewBox,
                canvasSize: viewportSize,
                scale: totalScale,
                offset: totalOffset
            )

            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || route == nil)) { timeline in
                let dashPhase: CGFloat = reduceMotion
                    ? 0
                    : -CGFloat(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.0)) * 22.0

                Canvas { context, _ in
                    drawCampusBase(
                        context: &context,
                        campusInfo: campusInfo,
                        transform: transform,
                        mapPalette: mapPalette
                    )
                    drawPaths(paths, context: &context, transform: transform)
                    drawGreenZonesAndTrees(
                        context: &context,
                        campusInfo: campusInfo,
                        transform: transform,
                        mapPalette: mapPalette
                    )
                    drawBuildings(
                        context: &context,
                        buildings: buildings,
                        selectedBuildingID: selectedBuildingID,
                        activeFloor: activeFloor,
                        transform: transform,
                        mapPalette: mapPalette
                    )
                    drawLandmarks(
                        context: &context,
                        campus: campusInfo.id,
                        transform: transform,
                        mapPalette: mapPalette
                    )
                    if let route {
                        drawWalkingRoute(
                            context: &context,
                            route: route,
                            dashPhase: dashPhase,
                            transform: transform,
                            mapPalette: mapPalette
                        )
                    }
                    drawOverlays(
                        context: &context,
                        gates: gates,
                        stairs: stairs,
                        wcs: wcs,
                        rooms: rooms,
                        selection: selection,
                        highlightedStairID: highlightedStairID,
                        categoryFilters: categoryFilters,
                        transform: transform,
                        mapPalette: mapPalette
                    )
                    drawRoadLabels(
                        context: &context,
                        labels: campusInfo.roadLabels,
                        transform: transform
                    )
                }
                .background(Self.color(fromHex: mapPalette.groundPlaneHex))
                .contentShape(Rectangle())
                .gesture(panGesture)
                .simultaneousGesture(zoomGesture(in: viewportSize))
                .onTapGesture { location in
                    handleTap(at: location, transform: transform)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                distanceScale(pointsPerMeter: transform.effectiveScale / MapElevationConstants.metersPerMapUnit)
                    .padding(18).allowsHitTesting(false)
            }
        }
        .onChange(of: controller.selectedCampus) { _, _ in
            resetCamera()
        }
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                liveDragOffset = value.translation
            }
            .onEnded { value in
                committedOffset = CGSize(
                    width: committedOffset.width + value.translation.width,
                    height: committedOffset.height + value.translation.height
                )
                liveDragOffset = .zero
            }
    }

    private func distanceScale(pointsPerMeter: CGFloat) -> some View {
        let meters = [50, 20, 10, 5, 2, 1].first { CGFloat($0) * pointsPerMeter <= 90 } ?? 1
        return VStack(alignment: .leading, spacing: 3) {
            Text("≈ \(meters) m").font(.caption2.monospacedDigit().weight(.semibold))
            HStack(spacing: 0) {
                Rectangle()
                Rectangle().opacity(0.25)
            }
            .frame(width: CGFloat(meters) * pointsPerMeter, height: 3)
        }
        .foregroundStyle(palette.primaryInk)
        .padding(6)
        .background(palette.canvas.opacity(0.84), in: .rect(cornerRadius: 6))
    }

    private func anchoredOffset(anchor: UnitPoint, size: CGSize, scale: CGFloat) -> CGSize {
        let ratio = scale / committedScale
        return CGSize(width: committedOffset.width * ratio + (anchor.x - 0.5) * size.width * (1 - ratio),
                      height: committedOffset.height * ratio + (anchor.y - 0.5) * size.height * (1 - ratio))
    }

    private func zoomGesture(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                zoomAnchor = value.startAnchor
                liveMagnification = value.magnification
            }
            .onEnded { value in
                let scale = clampedScale(committedScale * value.magnification)
                committedOffset = anchoredOffset(anchor: value.startAnchor, size: size, scale: scale)
                committedScale = scale
                liveMagnification = 1.0
            }
    }

    private func resetCamera() {
        withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
            committedScale = 1.0
            liveMagnification = 1.0
            committedOffset = .zero
            liveDragOffset = .zero
        }
    }

    private func clampedScale(_ raw: CGFloat) -> CGFloat {
        min(max(raw, 0.85), 3.8)
    }

    private func handleTap(at screenPoint: CGPoint, transform: MapViewportTransform) {
        let mapPoint = transform.mapPoint(for: screenPoint)
        let hitRadius = 22.0 / Double(transform.effectiveScale)
        let rooms = controller.activeFloorLevel == nil
            ? controller.currentRooms.filter { $0.position != nil && controller.categoryFilters.contains($0.category) }
            : controller.floorPlanRooms
        if let room = rooms.min(by: {
            ($0.position?.distance(to: mapPoint) ?? .infinity) < ($1.position?.distance(to: mapPoint) ?? .infinity)
        }), let pos = room.position, pos.distance(to: mapPoint) <= hitRadius * (controller.activeFloorLevel == nil ? 0.55 : 1) {
            controller.select(.room(room))
            return
        }

        if controller.categoryFilters.contains(.gate),
           let gate = controller.currentGates.min(by: { $0.position.distance(to: mapPoint) < $1.position.distance(to: mapPoint) }),
           gate.position.distance(to: mapPoint) <= hitRadius {
            controller.select(.gate(gate))
            return
        }

        if controller.categoryFilters.contains(.stair),
           let stair = controller.currentStairs.min(by: { $0.position.distance(to: mapPoint) < $1.position.distance(to: mapPoint) }),
           transform.showsDetails || stair.buildingID == controller.selectedBuilding?.id || stair.code == controller.highlightedStairID,
           stair.position.distance(to: mapPoint) <= hitRadius {
            controller.select(.stair(stair))
            return
        }

        if let building = controller.currentBuildings.first(where: { $0.contains(mapPoint) }) {
            controller.select(.building(building))
            return
        }

        controller.clearSelection()
    }

    private func drawCampusBase(
        context: inout GraphicsContext,
        campusInfo: CampusInfo,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        let boundaryPath = polygonPath(campusInfo.boundary, transform: transform)
        context.stroke(boundaryPath, with: .color(palette.primaryInk.opacity(0.05)),
                       style: StrokeStyle(lineWidth: 9, lineJoin: .round))
        context.fill(boundaryPath, with: .color(Self.color(fromHex: mapPalette.campusPadHex)))
        context.stroke(
            boundaryPath,
            with: .color(Self.color(fromHex: mapPalette.campusOutlineHex).opacity(0.65)),
            style: StrokeStyle(lineWidth: 1.5, lineJoin: .round)
        )

        if !campusInfo.internalRoadPolygon.isEmpty {
            let roadPath = polygonPath(campusInfo.internalRoadPolygon, transform: transform)
            context.fill(roadPath, with: .color(Self.color(fromHex: mapPalette.roadHex)))
        }
    }

    private func drawPaths(_ segments: [MapLineSegment2D], context: inout GraphicsContext,
                           transform: MapViewportTransform) {
        var paths = Path()
        for segment in segments {
            paths.move(to: transform.screenPoint(for: segment.start))
            paths.addLine(to: transform.screenPoint(for: segment.end))
        }
        let width = 8 * transform.effectiveScale
        context.stroke(paths, with: .color(palette.primaryInk.opacity(0.14)),
                       style: StrokeStyle(lineWidth: width + 1.4, lineCap: .round))
        context.stroke(paths, with: .color(palette.isDark ? Self.color(fromHex: "#475767") : .white),
                       style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private func drawGreenZonesAndTrees(
        context: inout GraphicsContext,
        campusInfo: CampusInfo,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        let greenColor = Self.color(fromHex: mapPalette.greenZoneHex)

        for zone in campusInfo.greenZones {
            let zonePath = polygonPath(zone.polygon, transform: transform)
            context.fill(zonePath, with: .color(greenColor.opacity(palette.isDark ? 0.55 : 0.72)))

            context.drawLayer { lawn in
                lawn.clip(to: zonePath)
                let bounds = zonePath.boundingRect
                let band = max(4, 12 * transform.effectiveScale)
                for y in stride(from: bounds.minY, to: bounds.maxY, by: band * 2) {
                    lawn.fill(Path(CGRect(x: bounds.minX, y: y, width: bounds.width, height: band)),
                              with: .color(.white.opacity(0.085)))
                }
            }
            if zone.isCourt {
                let courtPath = polygonPath(zone.courtBoundary, transform: transform)
                context.stroke(courtPath, with: .color(Color.white.opacity(0.65)), lineWidth: 1.0)
                for segment in zone.courtLines {
                    var line = Path()
                    line.move(to: transform.screenPoint(for: segment.start))
                    line.addLine(to: transform.screenPoint(for: segment.end))
                    context.stroke(line, with: .color(Color.white.opacity(0.65)), lineWidth: 1.0)
                }
            }
        }

        for tree in campusInfo.trees {
            let center = transform.screenPoint(for: tree.position)
            let radius = max(4.0, CGFloat(tree.radius * 0.42) * transform.effectiveScale)
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            let canopy = Path(ellipseIn: rect)
            context.fill(Path(ellipseIn: rect.offsetBy(dx: radius * 0.24, dy: radius * 0.35)),
                         with: .color(.black.opacity(0.17)))
            context.fill(canopy, with: .radialGradient(
                Gradient(colors: [greenColor, palette.isDark ? Self.color(fromHex: "#204940") : Self.color(fromHex: "#43806c")]),
                center: CGPoint(x: center.x - radius * 0.35, y: center.y - radius * 0.4),
                startRadius: 0, endRadius: radius * 1.6))
            context.stroke(canopy, with: .color(.white.opacity(0.4)), lineWidth: 0.65)
        }
    }

    private func drawBuildings(
        context: inout GraphicsContext,
        buildings: [CampusBuilding],
        selectedBuildingID: String?,
        activeFloor: Int?,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        let baseFill = Self.color(fromHex: mapPalette.buildingRoofHex)
        let wallStroke = Self.color(fromHex: mapPalette.buildingWallHex).opacity(0.55)
        let selectedFill = Self.color(fromHex: mapPalette.selectedGoldHex)
        let selectedStroke = Self.color(fromHex: mapPalette.selectedWallHex)
        let radarBody = Self.color(fromHex: mapPalette.radarBodyHex)
        let radarDome = Self.color(fromHex: mapPalette.radarDomeHex)

        for building in buildings {
            let isSelected = building.id == selectedBuildingID
            let visibility = controller.visibleFloors(for: building)

            if let radarSpec = building.radarSpec {
                let center = transform.screenPoint(for: radarSpec.center)
                let outerR = CGFloat(radarSpec.footprintRadius * 0.72) * transform.effectiveScale
                let innerR = CGFloat(radarSpec.domeRadius * 0.78) * transform.effectiveScale
                let outerRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
                let innerRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)

                context.fill(Path(ellipseIn: outerRect), with: .color(isSelected ? selectedFill : radarBody))
                context.stroke(Path(ellipseIn: outerRect), with: .color(isSelected ? selectedStroke : wallStroke), lineWidth: isSelected ? 2.0 : 1.0)
                context.fill(
                    Path(ellipseIn: innerRect),
                    with: .color(radarDome.opacity(visibility.radarDomeOpacity))
                )
            } else {
                for (index, block) in building.allBlocks.enumerated() {
                    let polygon = (activeFloor == 0 && isSelected ? block.recessedGroundPolygon : nil) ?? block.polygon
                    guard polygon.count >= 3 else { continue }
                    let path = polygonPath(polygon, transform: transform)

                    if block.isParking {
                        context.fill(path, with: .color(palette.elevatedSurface.opacity(0.85)))
                        context.stroke(path, with: .color(palette.hairline), lineWidth: 1.0)
                        for stripe in Yak40Descriptor.parkingBayStripes(for: polygon) {
                            var line = Path()
                            line.move(to: transform.screenPoint(for: stripe.start))
                            line.addLine(to: transform.screenPoint(for: stripe.end))
                            context.stroke(line, with: .color(palette.secondaryInk.opacity(0.35)), lineWidth: 0.75)
                        }
                        continue
                    }

                    let isHighlightedBlock = isSelected
                        && (visibility.highlightedBlockIndices.isEmpty || visibility.highlightedBlockIndices.contains(index))
                    let blockFill: Color = if isHighlightedBlock {
                        selectedFill
                    } else if block.isSkybridge {
                        baseFill.opacity(0.68)
                    } else if block.isAuditorium {
                        Self.color(fromHex: mapPalette.auditoriumWallHex)
                    } else {
                        baseFill
                    }

                    let drop = min(8, CGFloat(block.floorCount + 1) * transform.effectiveScale)
                    context.fill(path.applying(.init(translationX: drop * 0.5, y: drop)),
                                 with: .color(.black.opacity(0.21)))
                    context.fill(path, with: .color(blockFill))
                    context.drawLayer { roof in
                        roof.clip(to: path)
                        roof.stroke(path, with: .color(.white.opacity(0.33)), lineWidth: 5)
                        if block.hasTerrace {
                            let border = path.applying(.init(translationX: 0, y: 2))
                            roof.stroke(border, with: .color(.black.opacity(0.14)), lineWidth: 1)
                        }
                        if transform.showsDetails && !block.isSkybridge {
                            for column in block.columns + block.autoGeneratedColumnPositions() {
                                let at = transform.screenPoint(for: column)
                                roof.fill(Path(CGRect(x: at.x-1.4, y: at.y-1.4, width: 2.8, height: 2.8)),
                                          with: .color(.white.opacity(0.6)))
                            }
                        }
                    }
                    context.stroke(
                        path,
                        with: .color(isHighlightedBlock ? selectedStroke : wallStroke),
                        lineWidth: isHighlightedBlock ? 2.0 : 1.0
                    )
                }
            }

            if isSelected && !controller.floorPlanRooms.isEmpty { continue }
            for label in building.labels {
                let pos = transform.screenPoint(for: label.position)
                let useFullName = transform.effectiveScale > 1.22
                let resolved = context.resolve(
                    Text(useFullName ? label.text : label.compactText)
                        .font(.system(size: useFullName ? 11 : 12, weight: .bold))
                        .foregroundStyle(isSelected ? Color.black : Color.white)
                )
                let size = resolved.measure(in: transform.canvasSize)
                let bounds = CGRect(x: pos.x - size.width / 2 - 5, y: pos.y - size.height / 2 - 2,
                                    width: size.width + 10, height: size.height + 4)
                let plaque = Path(roundedRect: bounds, cornerRadius: 5)
                context.fill(plaque, with: .color(isSelected ? selectedFill : Self.color(fromHex: "#142f49")))
                context.stroke(plaque, with: .color(.white.opacity(0.64)), lineWidth: 0.7)
                context.draw(resolved, at: pos, anchor: .center)
            }
        }
    }

    private func drawLandmarks(
        context: inout GraphicsContext,
        campus: CampusID,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        switch campus {
        case .cs1:
            let gate = LandmarkDescriptors.wingGate
            let roof = gate.canopy
            let canopy = polygonPath([
                gate.point2D(alongRatio: roof.rootAlongRatio, normalOffset: roof.rootInnerOffset),
                gate.point2D(alongRatio: roof.rootAlongRatio, normalOffset: roof.rootOuterOffset),
                gate.point2D(alongRatio: roof.tipAlongRatio, normalOffset: roof.tipOffset)
            ], transform: transform)
            context.fill(canopy, with: .color(Self.color(fromHex: mapPalette.selectedGoldHex)))
            context.stroke(canopy, with: .color(Self.color(fromHex: mapPalette.selectedWallHex)), lineWidth: 1)
        case .cs2:
            let yak = LandmarkDescriptors.yak40
            let center = transform.screenPoint(for: yak.anchor2D)
            context.drawLayer { plane in
                plane.translateBy(x: center.x, y: center.y)
                let scale = max(0.65, transform.effectiveScale * yak.scale)
                plane.scaleBy(x: scale, y: scale)
                for wing in [yak.mainWings, yak.horizontalStabilizers] {
                    for side in [-1.0, 1.0] {
                        var path = Path()
                        path.addLines(wing.planformPolygon.map { CGPoint(x: wing.rootX + $0.x, y: side * $0.y) })
                        path.closeSubpath()
                        plane.fill(path, with: .color(.white))
                        plane.stroke(path, with: .color(.gray), lineWidth: 0.55)
                    }
                }
                let hull = Path(roundedRect: CGRect(x: -20, y: -3, width: 43, height: 6), cornerRadius: 3)
                plane.fill(hull, with: .color(.white))
                plane.stroke(hull, with: .color(Self.color(fromHex: "#266eb0")), lineWidth: 0.9)
                for side in [-1.0, 1.0] {
                    plane.fill(Path(roundedRect: CGRect(x: 12, y: side * 5 - 1.4, width: 7, height: 2.8),
                                    cornerRadius: 1), with: .color(.white))
                }
            }
        }
    }

    private func drawWalkingRoute(
        context: inout GraphicsContext,
        route: WalkingRoute,
        dashPhase: CGFloat,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        guard route.points2D.count >= 2 else { return }

        var path = Path()
        path.move(to: transform.screenPoint(for: route.points2D[0]))
        for point in route.points2D.dropFirst() {
            path.addLine(to: transform.screenPoint(for: point))
        }

        let routeColor = Self.color(fromHex: mapPalette.walkingRouteHex)
        let accentColor = Self.color(fromHex: mapPalette.walkingRouteAccentHex)

        context.stroke(
            path,
            with: .color(routeColor.opacity(0.32)),
            style: StrokeStyle(lineWidth: 7.0, lineCap: .round, lineJoin: .round)
        )
        context.stroke(
            path,
            with: .color(routeColor),
            style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
        )
        context.stroke(
            path,
            with: .color(accentColor),
            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 8], dashPhase: dashPhase)
        )

        if let start = route.points2D.first {
            let p = transform.screenPoint(for: start)
            let rect = CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)
            context.fill(Path(ellipseIn: rect), with: .color(palette.success))
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white), lineWidth: 1.5)
        }

        if let end = route.points2D.last {
            let p = transform.screenPoint(for: end)
            let outer = CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)
            let inner = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
            context.fill(Path(ellipseIn: outer), with: .color(routeColor.opacity(0.28)))
            context.fill(Path(ellipseIn: inner), with: .color(routeColor))
            context.stroke(Path(ellipseIn: inner), with: .color(Color.white), lineWidth: 1.5)
        }
    }

    private func drawOverlays(
        context: inout GraphicsContext,
        gates: [CampusGate],
        stairs: [CampusStaircase],
        wcs: [CampusWC],
        rooms: [CampusRoom],
        selection: MapSelection?,
        highlightedStairID: String?,
        categoryFilters: Set<MapCategory>,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        if transform.showsDetails && categoryFilters.contains(.wc) {
            for wc in wcs {
                let p = transform.screenPoint(for: wc.position)
                let rect = CGRect(x: p.x - 8, y: p.y - 6, width: 16, height: 12)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 3),
                    with: .color(palette.surface.opacity(0.92))
                )
                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 3),
                    with: .color(palette.hairline),
                    lineWidth: 0.75
                )
                let text = context.resolve(
                    Text("WC")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.secondaryInk)
                )
                context.draw(text, at: p, anchor: .center)
            }
        }

        if categoryFilters.contains(.stair) {
            for stair in stairs {
                let p = transform.screenPoint(for: stair.position)
                let isActive = highlightedStairID == stair.code
                guard isActive || transform.showsDetails || selection?.buildingID == stair.buildingID else { continue }
                let radius: CGFloat = isActive ? 10 : 8
                let rect = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
                let fillColor = isActive ? Self.color(fromHex: mapPalette.walkingRouteHex) : palette.surface
                let inkColor = isActive ? Color.white : palette.primaryInk

                context.fill(Path(ellipseIn: rect), with: .color(fillColor))
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(isActive ? Color.white : palette.accentBlue),
                    lineWidth: isActive ? 1.8 : 1.1
                )
                let label = context.resolve(
                    Text(stair.code)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(inkColor)
                )
                context.draw(label, at: p, anchor: .center)
            }
        }

        if categoryFilters.contains(.gate) {
            for gate in gates {
                let p = transform.screenPoint(for: gate.position)
                let isSelectedGate: Bool = if case let .gate(selected) = selection {
                    selected.id == gate.id
                } else {
                    false
                }
                let rect = CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(isSelectedGate ? palette.accentCopper : palette.success)
                )
                context.stroke(Path(ellipseIn: rect), with: .color(Color.white), lineWidth: 1.5)
                let label = context.resolve(
                    Text(gate.pinCode)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white)
                )
                context.draw(label, at: p, anchor: .center)
            }
        }

        // Draw the selected room last. Neighboring rooms become dots at low zoom.
        for room in rooms.sorted(by: { $0.id != selection?.id && $1.id == selection?.id }) {
            guard let position = room.position else { continue }
            let p = transform.screenPoint(for: position)
            let focused = room.id == selection?.id
            let point = Path(ellipseIn: CGRect(x: p.x-3, y: p.y-3, width: 6, height: 6))
            context.fill(point, with: .color(Self.color(fromHex: "#123461")))
            context.stroke(point, with: .color(.white), lineWidth: 1)
            guard focused || transform.showsDetails else { continue }
            let label = context.resolve(Text(room.code).font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white))
            let width = label.measure(in: transform.canvasSize).width + 10
            let plaque = Path(roundedRect: CGRect(x: p.x-width/2, y: p.y-22, width: width, height: 18), cornerRadius: 5)
            context.fill(plaque, with: .color(Self.color(fromHex: focused ? "#0657ba" : "#143555")))
            context.stroke(plaque, with: .color(.white), lineWidth: 1)
            context.draw(label, at: CGPoint(x: p.x, y: p.y-13), anchor: .center)
        }
    }

    private func drawRoadLabels(
        context: inout GraphicsContext,
        labels: [CampusRoadLabel],
        transform: MapViewportTransform
    ) {
        for road in labels {
            var p = transform.screenPoint(for: road.position)
            let resolved = context.resolve(
                Text(road.text.replacingOccurrences(of: "ĐƯỜNG ", with: ""))
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(palette.secondaryInk.opacity(0.85))
            )
            if road.id == "cs1-road-nvt" {
                p.y += 24
                p.x += 15
            } else {
                p.y -= 15
            }
            context.drawLayer { layer in
                layer.translateBy(x: p.x, y: p.y)
                layer.rotate(by: .degrees(road.rotationDegrees))
                layer.draw(resolved, at: .zero, anchor: .center)
            }
        }
    }

    private func polygonPath(_ points: [MapPoint2D], transform: MapViewportTransform) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: transform.screenPoint(for: first))
        for point in points.dropFirst() {
            path.addLine(to: transform.screenPoint(for: point))
        }
        path.closeSubpath()
        return path
    }

    static func color(fromHex raw: String) -> Color {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard let value = UInt32(cleaned, radix: 16) else {
            return .gray
        }
        return VAUSRGB(hex: value).color
    }
}

private struct MapViewportTransform {
    let viewBox: MapViewBox
    let canvasSize: CGSize
    let baseScale: CGFloat
    let effectiveScale: CGFloat
    let originOffset: CGPoint
    var showsDetails: Bool { effectiveScale >= 0.92 }

    init(viewBox: MapViewBox, canvasSize: CGSize, scale: CGFloat, offset: CGSize) {
        self.viewBox = viewBox
        self.canvasSize = canvasSize
        let padding: CGFloat = 24
        let usableW = max(1, canvasSize.width - padding * 2)
        let usableH = max(1, canvasSize.height - padding * 2)
        let scaleX = usableW / max(1, CGFloat(viewBox.width))
        let scaleY = usableH / max(1, CGFloat(viewBox.height))
        self.baseScale = min(scaleX, scaleY)
        self.effectiveScale = baseScale * scale

        let centerScreenX = canvasSize.width * 0.5 + offset.width
        let centerScreenY = canvasSize.height * 0.5 + offset.height
        let mapCenterX = CGFloat(viewBox.x + viewBox.width * 0.5)
        let mapCenterY = CGFloat(viewBox.y + viewBox.height * 0.5)
        self.originOffset = CGPoint(
            x: centerScreenX - mapCenterX * effectiveScale,
            y: centerScreenY - mapCenterY * effectiveScale
        )
    }

    func screenPoint(for mapPoint: MapPoint2D) -> CGPoint {
        CGPoint(
            x: CGFloat(mapPoint.x) * effectiveScale + originOffset.x,
            y: CGFloat(mapPoint.y) * effectiveScale + originOffset.y
        )
    }

    func mapPoint(for screenPoint: CGPoint) -> MapPoint2D {
        MapPoint2D(
            x: Double((screenPoint.x - originOffset.x) / max(0.0001, effectiveScale)),
            y: Double((screenPoint.y - originOffset.y) / max(0.0001, effectiveScale))
        )
    }
}
