import Foundation
import SceneKit
import UIKit
import VAUMapEngine

enum CampusLandmarkBuilder {
    static func buildWingGate(
        descriptor: WingGateDescriptor,
        viewBox: MapViewBox
    ) -> SCNNode {
        let root = SCNNode()
        root.name = "entity:gate:\(descriptor.gateID)"

        let structureYaw = Float(descriptor.structureYawRadians)
        let frontYaw = Float(descriptor.frontFaceYawRadians)

        // 1. Ribbed main concrete pillar + horizontal decorative seam grooves.
        let pillarNode = makeBoxNode(
            spec: descriptor.pillar,
            descriptor: descriptor,
            viewBox: viewBox,
            yaw: structureYaw
        )
        root.addChildNode(pillarNode)

        let seamMat = CampusSceneBuilder.makeMaterial(hex: descriptor.pillarSeamColorHex, roughness: 0.72)
        for index in 1...max(1, descriptor.pillarHorizontalSeamCount) {
            let fraction = Double(index) / Double(descriptor.pillarHorizontalSeamCount + 1)
            let y = descriptor.pillar.height * fraction
            let pos = descriptor.worldPoint(
                alongRatio: descriptor.pillar.alongRatio,
                normalOffset: descriptor.pillarSeamNormalOffset,
                elevation: y,
                in: viewBox
            )
            let groove = SCNBox(
                width: CGFloat(descriptor.pillar.width * 0.94),
                height: 0.25,
                length: 0.25,
                chamferRadius: 0
            )
            groove.materials = [seamMat]
            let grooveNode = SCNNode(geometry: groove)
            grooveNode.position = SCNVector3(Float(pos.x), Float(pos.y), Float(pos.z))
            grooveNode.eulerAngles.y = structureYaw
            root.addChildNode(grooveNode)
        }

        // 2. VAU address plaque mounted on pillar front face.
        let plaquePlane = SCNPlane(
            width: CGFloat(descriptor.plaque.width),
            height: CGFloat(descriptor.plaque.height)
        )
        let plaqueMat = SCNMaterial()
        plaqueMat.diffuse.contents = makeWingGatePlaqueImage(spec: descriptor.plaque)
        plaqueMat.lightingModel = .constant
        plaqueMat.isDoubleSided = true
        plaquePlane.materials = [plaqueMat]
        let plaqueNode = SCNNode(geometry: plaquePlane)
        let plaquePos = descriptor.worldPoint(
            alongRatio: descriptor.plaque.alongRatio,
            normalOffset: descriptor.plaque.normalOffset,
            elevation: descriptor.plaque.centerY,
            in: viewBox
        )
        plaqueNode.position = SCNVector3(Float(plaquePos.x), Float(plaquePos.y), Float(plaquePos.z))
        plaqueNode.eulerAngles.y = frontYaw
        root.addChildNode(plaqueNode)

        // 3. Guardhouse lobby glass + vertical structural divider.
        root.addChildNode(
            makeBoxNode(spec: descriptor.lobbyGlass, descriptor: descriptor, viewBox: viewBox, yaw: structureYaw)
        )
        root.addChildNode(
            makeBoxNode(spec: descriptor.lobbyDivider, descriptor: descriptor, viewBox: viewBox, yaw: structureYaw)
        )

        // 4. Swept triangular aircraft-wing canopy mesh + underside panel seams.
        let canopyNode = buildCanopyMeshNode(descriptor: descriptor, viewBox: viewBox)
        root.addChildNode(canopyNode)

        // 5. Overhead VAU signage banner.
        let signPlane = SCNPlane(
            width: CGFloat(descriptor.signage.width),
            height: CGFloat(descriptor.signage.height)
        )
        let signMat = SCNMaterial()
        signMat.diffuse.contents = makeWingGateSignageImage(spec: descriptor.signage)
        signMat.lightingModel = .constant
        signMat.isDoubleSided = true
        signPlane.materials = [signMat]
        let signNode = SCNNode(geometry: signPlane)
        let signPos = descriptor.worldPoint(
            alongRatio: descriptor.signage.alongRatio,
            normalOffset: descriptor.signage.normalOffset,
            elevation: descriptor.signage.centerY,
            in: viewBox
        )
        signNode.position = SCNVector3(Float(signPos.x), Float(signPos.y), Float(signPos.z))
        signNode.eulerAngles.y = frontYaw
        root.addChildNode(signNode)

        // 6. Flagpole and national Vietnam flag with subtle breeze sway.
        root.addChildNode(buildVietnamFlagNode(descriptor: descriptor, viewBox: viewBox, yaw: structureYaw))

        // 7. Sliding entry gate barrier.
        let fenceLength = max(
            1.0,
            (descriptor.slidingGate.endAlongRatio - descriptor.slidingGate.startAlongRatio) * descriptor.baselineLength
        )
        let fenceMidRatio = (descriptor.slidingGate.startAlongRatio + descriptor.slidingGate.endAlongRatio) * 0.5
        let fencePos = descriptor.worldPoint(
            alongRatio: fenceMidRatio,
            normalOffset: descriptor.slidingGate.normalOffset,
            elevation: descriptor.slidingGate.centerY,
            in: viewBox
        )
        let fenceBox = SCNBox(
            width: CGFloat(fenceLength),
            height: CGFloat(descriptor.slidingGate.height),
            length: CGFloat(descriptor.slidingGate.depth),
            chamferRadius: 0.08
        )
        fenceBox.materials = [CampusSceneBuilder.makeMaterial(hex: descriptor.slidingGate.colorHex, roughness: 0.65)]
        let fenceNode = SCNNode(geometry: fenceBox)
        fenceNode.position = SCNVector3(Float(fencePos.x), Float(fencePos.y), Float(fencePos.z))
        fenceNode.eulerAngles.y = structureYaw
        root.addChildNode(fenceNode)

        return root
    }

    static func buildYak40(
        descriptor: Yak40Descriptor,
        viewBox: MapViewBox
    ) -> SCNNode {
        let root = SCNNode()
        root.name = "entity:building:\(descriptor.buildingID)"
        let anchor = descriptor.worldAnchor(in: viewBox)
        root.position = SCNVector3(Float(anchor.x), Float(anchor.y), Float(anchor.z))
        let s = Float(descriptor.scale)
        root.scale = SCNVector3(s, s, s)

        let bodyMat = SCNMaterial()
        bodyMat.lightingModel = .physicallyBased
        bodyMat.diffuse.contents = makeYak40FuselageTexture(descriptor: descriptor)
        bodyMat.roughness.contents = 0.35
        bodyMat.metalness.contents = 0.15

        let wingMat = CampusSceneBuilder.makeMaterial(hex: descriptor.fuselageColorHex, roughness: 0.42)
        let engineMat = CampusSceneBuilder.makeMaterial(hex: descriptor.sideEngines.colorHex, roughness: 0.35)
        let cockpitMat = CampusSceneBuilder.makeMaterial(hex: descriptor.cockpitColorHex, roughness: 0.18)
        let strutMat = CampusSceneBuilder.makeMaterial(hex: descriptor.landingGear.strutColorHex, roughness: 0.4)
        let tireMat = CampusSceneBuilder.makeMaterial(hex: descriptor.landingGear.tireColorHex, roughness: 0.88)

        // 1. Main cylindrical fuselage oriented along local X axis.
        let fuselage = SCNCylinder(
            radius: CGFloat(descriptor.fuselageRadius),
            height: CGFloat(descriptor.fuselageLength)
        )
        fuselage.radialSegmentCount = 24
        fuselage.materials = [bodyMat, wingMat, wingMat]
        let fuselageNode = SCNNode(geometry: fuselage)
        fuselageNode.eulerAngles.z = .pi / 2
        fuselageNode.position = SCNVector3(0, Float(descriptor.fuselageCenterY), 0)
        root.addChildNode(fuselageNode)

        // 2. Aerodynamic nose radome.
        let nose = SCNSphere(radius: CGFloat(descriptor.fuselageRadius))
        nose.segmentCount = 20
        nose.materials = [wingMat]
        let noseNode = SCNNode(geometry: nose)
        noseNode.position = SCNVector3(
            Float(descriptor.noseLocalPosition.x),
            Float(descriptor.noseLocalPosition.y),
            Float(descriptor.noseLocalPosition.z)
        )
        noseNode.scale = SCNVector3(
            Float(descriptor.noseScale.y),
            Float(descriptor.noseScale.x),
            Float(descriptor.noseScale.z)
        )
        root.addChildNode(noseNode)

        // 3. Cockpit dark glazing.
        let cockpit = SCNBox(
            width: CGFloat(descriptor.cockpitSize.x),
            height: CGFloat(descriptor.cockpitSize.y),
            length: CGFloat(descriptor.cockpitSize.z),
            chamferRadius: 0.25
        )
        cockpit.materials = [cockpitMat]
        let cockpitNode = SCNNode(geometry: cockpit)
        cockpitNode.position = SCNVector3(
            Float(descriptor.cockpitLocalPosition.x),
            Float(descriptor.cockpitLocalPosition.y),
            Float(descriptor.cockpitLocalPosition.z)
        )
        cockpitNode.eulerAngles.z = Float(descriptor.cockpitRotationZRadians)
        root.addChildNode(cockpitNode)

        // 4. Tapered rear fuselage tail cone.
        let tailCone = SCNCone(
            topRadius: CGFloat(descriptor.tailConeRearRadius),
            bottomRadius: CGFloat(descriptor.tailConeFrontRadius),
            height: CGFloat(descriptor.tailConeLength)
        )
        tailCone.radialSegmentCount = 20
        tailCone.materials = [wingMat]
        let tailConeNode = SCNNode(geometry: tailCone)
        tailConeNode.eulerAngles.z = -.pi / 2
        tailConeNode.position = SCNVector3(
            Float(descriptor.tailConeLocalPosition.x),
            Float(descriptor.tailConeLocalPosition.y),
            Float(descriptor.tailConeLocalPosition.z)
        )
        root.addChildNode(tailConeNode)

        // 5. Left & right swept main wings.
        addSweptWingPair(to: root, spec: descriptor.mainWings, material: wingMat)

        // 6. Swept vertical tail fin + VAU tail emblem + T-tail horizontal stabilizers.
        let finNode = buildVerticalFinNode(descriptor: descriptor, material: wingMat)
        root.addChildNode(finNode)
        addSweptWingPair(to: root, spec: descriptor.horizontalStabilizers, material: wingMat)

        let logoPlane = SCNPlane(
            width: CGFloat(descriptor.tailLogoWidth),
            height: CGFloat(descriptor.tailLogoHeight)
        )
        let logoMat = SCNMaterial()
        logoMat.diffuse.contents = makeYak40TailLogoImage(tintHex: descriptor.tailLogoTintHex)
        logoMat.lightingModel = .constant
        logoMat.isDoubleSided = true
        logoPlane.materials = [logoMat]

        for side in [-1.0, 1.0] {
            let emblem = SCNNode(geometry: logoPlane)
            emblem.position = SCNVector3(
                Float(descriptor.tailLogoLocalX),
                Float(descriptor.tailLogoLocalY),
                Float(side * descriptor.tailLogoLateralOffsetZ)
            )
            root.addChildNode(emblem)
        }

        // 7. Three rear jet engines (2 side pods + 1 dorsal center S-duct & tail exhaust).
        let pod = descriptor.sideEngines
        for side in [-1.0, 1.0] {
            let nacelle = SCNCone(
                topRadius: CGFloat(pod.rearRadius),
                bottomRadius: CGFloat(pod.frontRadius),
                height: CGFloat(pod.length)
            )
            nacelle.radialSegmentCount = 16
            nacelle.materials = [engineMat]
            let podNode = SCNNode(geometry: nacelle)
            podNode.eulerAngles.z = -.pi / 2
            podNode.position = SCNVector3(
                Float(pod.localX),
                Float(pod.localY),
                Float(side * pod.lateralOffsetZ)
            )
            root.addChildNode(podNode)

            let pylon = SCNBox(
                width: CGFloat(pod.pylonSize.x),
                height: CGFloat(pod.pylonSize.y),
                length: CGFloat(pod.pylonSize.z),
                chamferRadius: 0.05
            )
            pylon.materials = [engineMat]
            let pylonNode = SCNNode(geometry: pylon)
            pylonNode.position = SCNVector3(
                Float(pod.localX),
                Float(pod.localY),
                Float(side * pod.pylonLateralOffsetZ)
            )
            root.addChildNode(pylonNode)
        }

        let centerIntake = SCNBox(
            width: CGFloat(descriptor.centerEngineIntakeSize.x),
            height: CGFloat(descriptor.centerEngineIntakeSize.y),
            length: CGFloat(descriptor.centerEngineIntakeSize.z),
            chamferRadius: 0.35
        )
        centerIntake.materials = [engineMat]
        let intakeNode = SCNNode(geometry: centerIntake)
        intakeNode.position = SCNVector3(
            Float(descriptor.centerEngineIntakePosition.x),
            Float(descriptor.centerEngineIntakePosition.y),
            Float(descriptor.centerEngineIntakePosition.z)
        )
        root.addChildNode(intakeNode)

        let exhaust = SCNCylinder(
            radius: CGFloat(descriptor.tailExhaustRadius),
            height: CGFloat(descriptor.tailExhaustLength)
        )
        exhaust.materials = [cockpitMat]
        let exhaustNode = SCNNode(geometry: exhaust)
        exhaustNode.eulerAngles.z = .pi / 2
        exhaustNode.position = SCNVector3(
            Float(descriptor.tailExhaustPosition.x),
            Float(descriptor.tailExhaustPosition.y),
            Float(descriptor.tailExhaustPosition.z)
        )
        root.addChildNode(exhaustNode)

        // 8. Tricycle landing gear struts and wheels.
        let gear = descriptor.landingGear
        for mount in gear.localMountPoints {
            let strut = SCNCylinder(
                radius: CGFloat(gear.strutRadius),
                height: CGFloat(gear.strutHeight)
            )
            strut.materials = [strutMat]
            let strutNode = SCNNode(geometry: strut)
            strutNode.position = SCNVector3(
                Float(mount.x),
                Float(gear.strutCenterY),
                Float(mount.y)
            )
            root.addChildNode(strutNode)

            let wheel = SCNCylinder(
                radius: CGFloat(gear.wheelRadius),
                height: CGFloat(gear.wheelWidth)
            )
            wheel.materials = [tireMat]
            let wheelNode = SCNNode(geometry: wheel)
            wheelNode.eulerAngles.x = .pi / 2
            wheelNode.position = SCNVector3(
                Float(mount.x),
                Float(gear.wheelCenterY),
                Float(mount.y)
            )
            root.addChildNode(wheelNode)
        }

        return root
    }

    private static func makeBoxNode(
        spec: WingGateBoxSpec,
        descriptor: WingGateDescriptor,
        viewBox: MapViewBox,
        yaw: Float
    ) -> SCNNode {
        let box = SCNBox(
            width: CGFloat(spec.width),
            height: CGFloat(spec.height),
            length: CGFloat(spec.depth),
            chamferRadius: 0.1
        )
        let mat = CampusSceneBuilder.makeMaterial(hex: spec.colorHex, roughness: spec.opacity < 1 ? 0.15 : 0.65)
        if spec.opacity < 1.0 {
            mat.transparency = CGFloat(spec.opacity)
        }
        box.materials = [mat]

        let node = SCNNode(geometry: box)
        let pos = descriptor.worldPoint(
            alongRatio: spec.alongRatio,
            normalOffset: spec.normalOffset,
            elevation: spec.centerY,
            in: viewBox
        )
        node.position = SCNVector3(Float(pos.x), Float(pos.y), Float(pos.z))
        node.eulerAngles.y = yaw
        return node
    }

    private static func buildCanopyMeshNode(
        descriptor: WingGateDescriptor,
        viewBox: MapViewBox
    ) -> SCNNode {
        let container = SCNNode()
        let vertices = descriptor.canopyWorldVertices(in: viewBox).map {
            SCNVector3(Float($0.x), Float($0.y), Float($0.z))
        }
        let indices: [UInt16] = descriptor.canopy.triangleIndices.flatMap { tri in
            tri.map { UInt16($0) }
        }

        let source = SCNGeometrySource(vertices: vertices)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [source], elements: [element])
        let canopyMat = CampusSceneBuilder.makeMaterial(hex: descriptor.canopy.colorHex, roughness: 0.45)
        canopyMat.isDoubleSided = true
        geometry.materials = [canopyMat]
        container.addChildNode(SCNNode(geometry: geometry))

        let seamMat = CampusSceneBuilder.makeMaterial(hex: descriptor.canopy.seamColorHex, roughness: 0.7)
        for segment in descriptor.canopyUndersideSeams(in: viewBox) {
            let start = SCNVector3(Float(segment.start.x), Float(segment.start.y), Float(segment.start.z))
            let end = SCNVector3(Float(segment.end.x), Float(segment.end.y), Float(segment.end.z))
            if let beam = makeSegmentBeam(from: start, to: end, radius: 0.14, material: seamMat) {
                container.addChildNode(beam)
            }
        }

        return container
    }

    private static func buildVietnamFlagNode(
        descriptor: WingGateDescriptor,
        viewBox: MapViewBox,
        yaw: Float
    ) -> SCNNode {
        let spec = descriptor.flag
        let group = SCNNode()

        let pole = SCNCone(
            topRadius: CGFloat(spec.poleTopRadius),
            bottomRadius: CGFloat(spec.poleBottomRadius),
            height: CGFloat(spec.poleHeight)
        )
        pole.materials = [CampusSceneBuilder.makeMaterial(hex: spec.poleColorHex, roughness: 0.3)]
        let polePos = descriptor.worldPoint(
            alongRatio: spec.poleAlongRatio,
            normalOffset: spec.poleNormalOffset,
            elevation: spec.poleHeight * 0.5,
            in: viewBox
        )
        let poleNode = SCNNode(geometry: pole)
        poleNode.position = SCNVector3(Float(polePos.x), Float(polePos.y), Float(polePos.z))
        group.addChildNode(poleNode)

        let flagPlane = SCNPlane(width: CGFloat(spec.flagWidth), height: CGFloat(spec.flagHeight))
        let flagMat = SCNMaterial()
        flagMat.diffuse.contents = makeVietnamFlagImage(spec: spec)
        flagMat.lightingModel = .constant
        flagMat.isDoubleSided = true
        flagPlane.materials = [flagMat]

        let flagNode = SCNNode(geometry: flagPlane)
        let u = descriptor.unitTangent2D
        let base2D = descriptor.point2D(alongRatio: spec.poleAlongRatio, normalOffset: spec.poleNormalOffset)
        let flag2D = MapPoint2D(
            x: base2D.x + u.x * spec.flagAlongOffset,
            y: base2D.y + u.y * spec.flagAlongOffset
        )
        let flagPos = viewBox.worldPosition(for: flag2D, elevation: spec.flagCenterY)
        flagNode.position = SCNVector3(Float(flagPos.x), Float(flagPos.y), Float(flagPos.z))
        flagNode.eulerAngles.y = yaw

        let swayLeft = SCNAction.rotateBy(x: 0, y: 0.08, z: 0, duration: 1.6)
        swayLeft.timingMode = .easeInEaseOut
        let swayRight = SCNAction.rotateBy(x: 0, y: -0.08, z: 0, duration: 1.6)
        swayRight.timingMode = .easeInEaseOut
        flagNode.runAction(.repeatForever(.sequence([swayLeft, swayRight])))
        group.addChildNode(flagNode)

        return group
    }

    private static func addSweptWingPair(
        to root: SCNNode,
        spec: SweptWingPairSpec,
        material: SCNMaterial
    ) {
        for side in [-1.0, 1.0] {
            let path = UIBezierPath()
            for (index, pt) in spec.planformPolygon.enumerated() {
                let point = CGPoint(x: pt.x, y: side * pt.y)
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            path.close()

            let shape = SCNShape(path: path, extrusionDepth: CGFloat(spec.thickness))
            shape.chamferRadius = 0.06
            shape.materials = [material]

            let wingNode = SCNNode(geometry: shape)
            wingNode.eulerAngles.x = -.pi / 2
            wingNode.position = SCNVector3(Float(spec.rootX), Float(spec.baseY), 0)
            root.addChildNode(wingNode)
        }
    }

    private static func buildVerticalFinNode(
        descriptor: Yak40Descriptor,
        material: SCNMaterial
    ) -> SCNNode {
        let path = UIBezierPath()
        for (index, pt) in descriptor.verticalFinProfile.enumerated() {
            let point = CGPoint(x: pt.x, y: pt.y)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: CGFloat(descriptor.verticalFinThickness))
        shape.chamferRadius = 0.06
        shape.materials = [material]

        let node = SCNNode(geometry: shape)
        node.position = SCNVector3(
            Float(descriptor.verticalFinLocalOrigin.x),
            Float(descriptor.verticalFinLocalOrigin.y),
            Float(descriptor.verticalFinLocalOrigin.z + descriptor.verticalFinThickness * 0.5)
        )
        return node
    }

    private static func makeSegmentBeam(
        from start: SCNVector3,
        to end: SCNVector3,
        radius: CGFloat,
        material: SCNMaterial
    ) -> SCNNode? {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let dz = end.z - start.z
        let length = sqrt(dx * dx + dy * dy + dz * dz)
        guard length > 0.05 else { return nil }

        let cyl = SCNCylinder(radius: radius, height: CGFloat(length))
        cyl.materials = [material]
        let node = SCNNode(geometry: cyl)
        node.position = SCNVector3(
            (start.x + end.x) * 0.5,
            (start.y + end.y) * 0.5,
            (start.z + end.z) * 0.5
        )
        node.look(at: end, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
        return node
    }

    private static func makeWingGatePlaqueImage(spec: WingGatePlaqueSpec) -> UIImage {
        let size = CGSize(width: 320, height: 240)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let tint = CampusSceneBuilder.uiColor(hex: spec.tintHex)
            UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            tint.setStroke()
            let border = UIBezierPath(rect: CGRect(x: 10, y: 10, width: size.width - 20, height: size.height - 20))
            border.lineWidth = 6
            border.stroke()

            let titleStyle = NSMutableParagraphStyle()
            titleStyle.alignment = .center
            ("VAU" as NSString).draw(
                in: CGRect(x: 20, y: 36, width: size.width - 40, height: 64),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 52, weight: .black),
                    .foregroundColor: tint,
                    .paragraphStyle: titleStyle,
                ]
            )

            let address = spec.addressLines.joined(separator: "\n")
            (address as NSString).draw(
                in: CGRect(x: 20, y: 120, width: size.width - 40, height: 90),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
                    .foregroundColor: tint,
                    .paragraphStyle: titleStyle,
                ]
            )
        }
    }

    private static func makeWingGateSignageImage(spec: WingGateSignageSpec) -> UIImage {
        let size = CGSize(width: 1024, height: 96)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            CampusSceneBuilder.uiColor(hex: spec.colorHex).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let style = NSMutableParagraphStyle()
            style.alignment = .center
            (spec.text as NSString).draw(
                in: CGRect(x: 16, y: 20, width: size.width - 32, height: 60),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 44, weight: .bold),
                    .foregroundColor: UIColor.white,
                    .paragraphStyle: style,
                ]
            )
        }
    }

    private static func makeVietnamFlagImage(spec: VietnamFlagSpec) -> UIImage {
        let size = CGSize(width: 300, height: 200)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            CampusSceneBuilder.uiColor(hex: spec.backgroundHex).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = size.width * CGFloat(spec.starOuterRadiusRatio)
            let innerR = size.width * CGFloat(spec.starInnerRadiusRatio)

            let starPath = UIBezierPath()
            for index in 0..<10 {
                let angle = -CGFloat.pi / 2 + CGFloat(index) * (.pi / 5)
                let radius = (index % 2 == 0) ? outerR : innerR
                let point = CGPoint(
                    x: center.x + cos(angle) * radius,
                    y: center.y + sin(angle) * radius
                )
                if index == 0 {
                    starPath.move(to: point)
                } else {
                    starPath.addLine(to: point)
                }
            }
            starPath.close()
            CampusSceneBuilder.uiColor(hex: spec.starHex).setFill()
            starPath.fill()
        }
    }

    private static func makeYak40FuselageTexture(descriptor: Yak40Descriptor) -> UIImage {
        let size = CGSize(width: 512, height: 256)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            CampusSceneBuilder.uiColor(hex: descriptor.fuselageColorHex).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // VAU blue aviation cheatline along cabin sides.
            let stripe = CampusSceneBuilder.uiColor(hex: descriptor.stripeColorHex)
            stripe.setFill()
            ctx.fill(CGRect(x: 0, y: 118, width: size.width, height: 20))

            // Oval passenger cabin windows.
            let windowColor = CampusSceneBuilder.uiColor(hex: descriptor.windowColorHex)
            windowColor.setFill()
            for index in 0..<10 {
                let x = 76 + CGFloat(index) * 36
                let oval = UIBezierPath(ovalIn: CGRect(x: x, y: 88, width: 18, height: 22))
                oval.fill()
            }
        }
    }

    private static func makeYak40TailLogoImage(tintHex: String) -> UIImage {
        let size = CGSize(width: 256, height: 144)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let tint = CampusSceneBuilder.uiColor(hex: tintHex)
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            ("VAU" as NSString).draw(
                in: CGRect(x: 8, y: 32, width: size.width - 16, height: 84),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 64, weight: .black),
                    .foregroundColor: tint,
                    .paragraphStyle: style,
                ]
            )
        }
    }
}
