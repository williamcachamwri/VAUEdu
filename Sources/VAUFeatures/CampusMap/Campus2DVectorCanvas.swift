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
    @State private var committedOffset: CGSize = .zero
    @State private var liveDragOffset: CGSize = .zero

    public init(controller: CampusMapController) {
        self.controller = controller
    }

    public var body: some View {
        let mapPalette: MapScenePalette = palette.isDark ? .obsidianDark : .daylight
        let campusInfo = controller.currentCampusInfo
        let buildings = controller.currentBuildings
        let stairs = controller.currentStairs
        let gates = controller.currentGates
        let wcs = controller.currentWCs
        let route = controller.activeRoute
        let selection = controller.selection
        let highlightedStairID = controller.highlightedStairID
        let categoryFilters = controller.categoryFilters
        let activeFloor = controller.activeFloorLevel
        let selectedBuildingID = controller.selectedBuilding?.id

        let totalScale = clampedScale(committedScale * liveMagnification)
        let totalOffset = CGSize(
            width: committedOffset.width + liveDragOffset.width,
            height: committedOffset.height + liveDragOffset.height
        )

        GeometryReader { proxy in
            let viewportSize = proxy.size
            let transform = MapViewportTransform(
                viewBox: campusInfo.viewBox,
                canvasSize: viewportSize,
                scale: totalScale,
                offset: totalOffset
            )

            TimelineView(.animation(paused: reduceMotion || route == nil)) { timeline in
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
                .simultaneousGesture(zoomGesture)
                .onTapGesture { location in
                    handleTap(at: location, transform: transform)
                }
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

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                liveMagnification = value.magnification
            }
            .onEnded { value in
                committedScale = clampedScale(committedScale * value.magnification)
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
        let hitRadius = max(14.0, 22.0 / Double(transform.effectiveScale))

        if controller.categoryFilters.contains(.gate),
           let gate = controller.currentGates.min(by: { $0.position.distance(to: mapPoint) < $1.position.distance(to: mapPoint) }),
           gate.position.distance(to: mapPoint) <= hitRadius {
            controller.select(.gate(gate))
            return
        }

        if controller.categoryFilters.contains(.stair),
           let stair = controller.currentStairs.min(by: { $0.position.distance(to: mapPoint) < $1.position.distance(to: mapPoint) }),
           stair.position.distance(to: mapPoint) <= hitRadius {
            controller.select(.stair(stair))
            return
        }

        let positionedRooms = controller.currentRooms.filter {
            $0.position != nil && controller.categoryFilters.contains($0.category)
        }
        if let room = positionedRooms.min(by: {
            ($0.position?.distance(to: mapPoint) ?? .infinity) < ($1.position?.distance(to: mapPoint) ?? .infinity)
        }),
           let roomPos = room.position,
           roomPos.distance(to: mapPoint) <= hitRadius * 0.9 {
            controller.select(.room(room))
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
            context.fill(
                Path(ellipseIn: rect),
                with: .color(greenColor.opacity(palette.isDark ? 0.34 : 0.38))
            )
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(greenColor.opacity(0.55)),
                lineWidth: 0.75
            )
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

                    context.fill(path, with: .color(blockFill))
                    context.stroke(
                        path,
                        with: .color(isHighlightedBlock ? selectedStroke : wallStroke),
                        lineWidth: isHighlightedBlock ? 2.0 : 1.0
                    )
                }
            }

            for label in building.labels {
                let pos = transform.screenPoint(for: label.position)
                let resolved = context.resolve(
                    Text(label.text)
                        .font(.system(size: label.isProminent ? 10 : 9, weight: .bold))
                        .foregroundStyle(isSelected ? Color.black : Color.white)
                )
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
            var baseline = Path()
            baseline.move(to: transform.screenPoint(for: gate.baselineStart))
            baseline.addLine(to: transform.screenPoint(for: gate.baselineEnd))
            context.stroke(
                baseline,
                with: .color(Self.color(fromHex: mapPalette.selectedGoldHex)),
                style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
            )

        case .cs2:
            let yak = LandmarkDescriptors.yak40
            let center = transform.screenPoint(for: yak.icon2DPosition)
            let badgeRect = CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)
            context.fill(
                Path(ellipseIn: badgeRect),
                with: .color(palette.surface.opacity(0.92))
            )
            context.stroke(
                Path(ellipseIn: badgeRect),
                with: .color(palette.accentCopper.opacity(0.75)),
                lineWidth: 1.2
            )
            let planeIcon = context.resolve(
                Text(Image(systemName: "airplane"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accentCopper)
            )
            context.draw(planeIcon, at: center, anchor: .center)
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
        selection: MapSelection?,
        highlightedStairID: String?,
        categoryFilters: Set<MapCategory>,
        transform: MapViewportTransform,
        mapPalette: MapScenePalette
    ) {
        if categoryFilters.contains(.wc) {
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

        if case let .room(room) = selection, let position = room.position {
            let p = transform.screenPoint(for: position)
            let pillRect = CGRect(x: p.x - 22, y: p.y - 18, width: 44, height: 18)
            context.fill(
                Path(roundedRect: pillRect, cornerRadius: 9),
                with: .color(palette.accentBlue)
            )
            context.stroke(
                Path(roundedRect: pillRect, cornerRadius: 9),
                with: .color(Color.white),
                lineWidth: 1.2
            )
            let label = context.resolve(
                Text(room.code)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
            )
            context.draw(label, at: CGPoint(x: p.x, y: p.y - 9), anchor: .center)
        }
    }

    private func drawRoadLabels(
        context: inout GraphicsContext,
        labels: [CampusRoadLabel],
        transform: MapViewportTransform
    ) {
        for road in labels {
            let p = transform.screenPoint(for: road.position)
            let resolved = context.resolve(
                Text(road.text)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(palette.secondaryInk.opacity(0.85))
            )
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
