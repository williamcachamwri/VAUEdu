import Foundation
import SceneKit
import UIKit
import VAUMapEngine

enum CampusRouteAnimator {
    static func clearRoute(from container: SCNNode) {
        for child in container.childNodes {
            child.removeAllActions()
            child.removeFromParentNode()
        }
    }

    static func renderRoute(
        _ route: WalkingRoute?,
        in container: SCNNode,
        campus: CampusID,
        palette: MapScenePalette,
        reduceMotion: Bool
    ) {
        clearRoute(from: container)
        guard let route, route.campus == campus, route.points3D.count >= 2 else {
            return
        }

        let routeColor = CampusSceneBuilder.uiColor(hex: palette.walkingRouteHex)
        let accentColor = CampusSceneBuilder.uiColor(hex: palette.walkingRouteAccentHex)
        let goldColor = CampusSceneBuilder.uiColor(hex: palette.selectedGoldHex)

        let tubeMaterial = SCNMaterial()
        tubeMaterial.lightingModel = .constant
        tubeMaterial.diffuse.contents = routeColor
        tubeMaterial.emission.contents = routeColor.withAlphaComponent(0.35)

        let xrayMaterial = SCNMaterial()
        xrayMaterial.lightingModel = .constant
        xrayMaterial.diffuse.contents = accentColor.withAlphaComponent(0.85)
        xrayMaterial.readsFromDepthBuffer = false
        xrayMaterial.writesToDepthBuffer = false

        let worldPoints = route.points3D.map {
            SCNVector3(Float($0.x), Float(MapElevationConstants.walkingPathElevation), Float($0.z))
        }

        let tubeRadius = CGFloat(MapElevationConstants.walkingTubeRadius)
        let coreRadius = max(0.45, tubeRadius * 0.42)

        for index in 0..<(worldPoints.count - 1) {
            let start = worldPoints[index]
            let end = worldPoints[index + 1]

            if let outerSegment = makePipeSegment(
                from: start,
                to: end,
                radius: tubeRadius,
                material: tubeMaterial
            ) {
                outerSegment.renderingOrder = 50
                container.addChildNode(outerSegment)
            }

            if let innerCore = makePipeSegment(
                from: start,
                to: end,
                radius: coreRadius,
                material: xrayMaterial
            ) {
                innerCore.renderingOrder = 100
                container.addChildNode(innerCore)
            }

            let joint = SCNSphere(radius: tubeRadius * 1.05)
            joint.segmentCount = 14
            joint.materials = [tubeMaterial]
            let jointNode = SCNNode(geometry: joint)
            jointNode.position = end
            jointNode.renderingOrder = 50
            container.addChildNode(jointNode)
        }

        // Origin gate glowing disc.
        if let first = worldPoints.first {
            let startDisc = SCNCylinder(
                radius: CGFloat(MapElevationConstants.walkingStartDiscRadius),
                height: CGFloat(MapElevationConstants.walkingStartDiscHeight)
            )
            let startMat = SCNMaterial()
            startMat.lightingModel = .constant
            startMat.diffuse.contents = UIColor(red: 0.20, green: 0.78, blue: 0.48, alpha: 0.95)
            startDisc.materials = [startMat]
            let discNode = SCNNode(geometry: startDisc)
            discNode.position = SCNVector3(first.x, Float(MapElevationConstants.walkingStartDiscHeight * 0.5), first.z)
            discNode.renderingOrder = 60
            container.addChildNode(discNode)
        }

        // Translucent gold vertical highlight column rising through target staircase.
        if let targetStair = CampusCatalog.stair(code: route.targetStairID) {
            let viewBox = CampusCatalog.campus(campus).viewBox
            let pos = viewBox.worldPosition(for: targetStair.effectivePosition, elevation: 0)
            let columnHeight = max(24.0, targetStair.shaft.topElevation + 14.0)
            let column = SCNCylinder(
                radius: CGFloat(MapElevationConstants.stairHighlightColumnRadius),
                height: CGFloat(columnHeight)
            )
            column.radialSegmentCount = 24
            let colMat = SCNMaterial()
            colMat.lightingModel = .constant
            colMat.diffuse.contents = goldColor.withAlphaComponent(0.42)
            colMat.emission.contents = goldColor.withAlphaComponent(0.32)
            colMat.isDoubleSided = true
            colMat.writesToDepthBuffer = false
            column.materials = [colMat]

            let columnNode = SCNNode(geometry: column)
            columnNode.position = SCNVector3(Float(pos.x), Float(columnHeight * 0.5), Float(pos.z))
            columnNode.renderingOrder = 90
            container.addChildNode(columnNode)

            if !reduceMotion {
                let pulseUp = SCNAction.fadeOpacity(to: 0.95, duration: 0.9)
                pulseUp.timingMode = .easeInEaseOut
                let pulseDown = SCNAction.fadeOpacity(to: 0.45, duration: 0.9)
                pulseDown.timingMode = .easeInEaseOut
                columnNode.runAction(.repeatForever(.sequence([pulseUp, pulseDown])))
            }
        }

        // Animated flow beads gliding from gate to staircase when motion is allowed.
        if !reduceMotion {
            addFlowBeads(
                along: worldPoints,
                in: container,
                color: accentColor
            )
        }
    }

    private static func addFlowBeads(
        along points: [SCNVector3],
        in container: SCNNode,
        color: UIColor
    ) {
        var segmentLengths: [Float] = []
        var totalLength: Float = 0
        for index in 0..<(points.count - 1) {
            let d = distance(points[index], points[index + 1])
            segmentLengths.append(d)
            totalLength += d
        }
        guard totalLength > 1.0 else { return }

        let totalDuration = max(2.2, min(7.0, Double(totalLength) / 48.0))
        let beadCount = min(6, max(2, Int(totalLength / 45.0)))

        let beadGeom = SCNSphere(radius: CGFloat(MapElevationConstants.walkingTubeRadius * 1.35))
        beadGeom.segmentCount = 12
        let beadMat = SCNMaterial()
        beadMat.lightingModel = .constant
        beadMat.diffuse.contents = color
        beadMat.readsFromDepthBuffer = false
        beadGeom.materials = [beadMat]

        for beadIndex in 0..<beadCount {
            let beadNode = SCNNode(geometry: beadGeom)
            beadNode.position = points[0]
            beadNode.opacity = 0.0
            beadNode.renderingOrder = 110
            container.addChildNode(beadNode)

            var legActions: [SCNAction] = [
                .move(to: points[0], duration: 0),
                .fadeIn(duration: 0.15),
            ]
            for segIndex in 0..<segmentLengths.count {
                let segLength = segmentLengths[segIndex]
                guard segLength > 0.01 else { continue }
                let segDuration = totalDuration * Double(segLength / totalLength)
                legActions.append(.move(to: points[segIndex + 1], duration: segDuration))
            }
            legActions.append(.fadeOut(duration: 0.15))

            let loop = SCNAction.repeatForever(.sequence(legActions))
            let staggerDelay = (totalDuration / Double(beadCount)) * Double(beadIndex)
            beadNode.runAction(.sequence([.wait(duration: staggerDelay), loop]))
        }
    }

    private static func makePipeSegment(
        from start: SCNVector3,
        to end: SCNVector3,
        radius: CGFloat,
        material: SCNMaterial
    ) -> SCNNode? {
        let len = distance(start, end)
        guard len > 0.05 else { return nil }

        let cylinder = SCNCylinder(radius: radius, height: CGFloat(len))
        cylinder.radialSegmentCount = 14
        cylinder.materials = [material]

        let node = SCNNode(geometry: cylinder)
        node.position = SCNVector3(
            (start.x + end.x) * 0.5,
            (start.y + end.y) * 0.5,
            (start.z + end.z) * 0.5
        )

        let dy = abs(end.y - start.y)
        let upVector = (dy > len * 0.99) ? SCNVector3(1, 0, 0) : SCNVector3(0, 1, 0)
        node.look(at: end, up: upVector, localFront: SCNVector3(0, 1, 0))
        return node
    }

    private static func distance(_ a: SCNVector3, _ b: SCNVector3) -> Float {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let dz = b.z - a.z
        return sqrt(dx * dx + dy * dy + dz * dz)
    }
}
