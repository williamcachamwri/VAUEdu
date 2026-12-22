import Foundation

public enum MapElevationConstants: Sendable {
    public static let floorHeight: Double = 7.0
    public static let slabHeight: Double = 6.7
    public static let floorGap: Double = 0.3
    public static let radarGroundHeight: Double = 24.4
    public static let radarFloorHeight: Double = 8.9
    public static let radarDomeRadius: Double = 22.0
    public static let radarBodyRadius: Double = 22.0 * 0.86
    public static let radarTotalHeight: Double = 24.4 + (2.0 * 8.9) + (22.0 * 1.37)
    public static let auditoriumHeight: Double = 18.0
    public static let terraceParapetHeight: Double = 2.0
    public static let terraceParapetThickness: Double = 0.9
    public static let walkingPathElevation: Double = 1.2
    public static let walkingTubeRadius: Double = 1.9
    public static let walkingStartDiscRadius: Double = 6.0
    public static let walkingStartDiscHeight: Double = 1.4
    public static let stairHighlightColumnRadius: Double = 3.2
    public static let stairBulkheadHeight: Double = 4.2
    public static let stairOutdoorCanopyClearance: Double = 3.2
    public static let parkingSlabElevation: Double = 0.25
    public static let parkingSlabThickness: Double = 0.3
    public static let parkingStripeElevation: Double = 0.7
    // Calibrated from the ~25m Nguyen Van Troi frontage (~91.4 map units).
    public static let metersPerMapUnit: Double = 0.275
    public static let walkingSpeedMetersPerSecond: Double = 1.35
}

public struct MapLineSegment3D: Codable, Hashable, Sendable {
    public let start: MapPoint3D
    public let end: MapPoint3D

    public init(start: MapPoint3D, end: MapPoint3D) {
        self.start = start
        self.end = end
    }
}

public struct WingGateBoxSpec: Codable, Hashable, Sendable {
    public let width: Double
    public let height: Double
    public let depth: Double
    public let alongRatio: Double
    public let normalOffset: Double
    public let centerY: Double
    public let colorHex: String
    public let opacity: Double

    public init(
        width: Double,
        height: Double,
        depth: Double,
        alongRatio: Double,
        normalOffset: Double,
        centerY: Double,
        colorHex: String,
        opacity: Double = 1.0
    ) {
        self.width = width
        self.height = height
        self.depth = depth
        self.alongRatio = alongRatio
        self.normalOffset = normalOffset
        self.centerY = centerY
        self.colorHex = colorHex
        self.opacity = opacity
    }
}

public struct WingGatePlaqueSpec: Codable, Hashable, Sendable {
    public let width: Double
    public let height: Double
    public let alongRatio: Double
    public let normalOffset: Double
    public let centerY: Double
    public let addressLines: [String]
    public let tintHex: String

    public init(
        width: Double,
        height: Double,
        alongRatio: Double,
        normalOffset: Double,
        centerY: Double,
        addressLines: [String],
        tintHex: String
    ) {
        self.width = width
        self.height = height
        self.alongRatio = alongRatio
        self.normalOffset = normalOffset
        self.centerY = centerY
        self.addressLines = addressLines
        self.tintHex = tintHex
    }
}

public struct WingCanopySpec: Codable, Hashable, Sendable {
    public let rootAlongRatio: Double
    public let tipAlongRatio: Double
    public let rootInnerOffset: Double
    public let rootOuterOffset: Double
    public let tipOffset: Double
    public let rootBottomY: Double
    public let tipBottomY: Double
    public let topY: Double
    public let colorHex: String
    public let seamColorHex: String
    public let longitudinalSeamDivisions: Int
    public let transverseSeamDivisions: Int
    public let triangleIndices: [[Int]]

    public init(
        rootAlongRatio: Double,
        tipAlongRatio: Double,
        rootInnerOffset: Double,
        rootOuterOffset: Double,
        tipOffset: Double,
        rootBottomY: Double,
        tipBottomY: Double,
        topY: Double,
        colorHex: String,
        seamColorHex: String,
        longitudinalSeamDivisions: Int,
        transverseSeamDivisions: Int,
        triangleIndices: [[Int]]
    ) {
        self.rootAlongRatio = rootAlongRatio
        self.tipAlongRatio = tipAlongRatio
        self.rootInnerOffset = rootInnerOffset
        self.rootOuterOffset = rootOuterOffset
        self.tipOffset = tipOffset
        self.rootBottomY = rootBottomY
        self.tipBottomY = tipBottomY
        self.topY = topY
        self.colorHex = colorHex
        self.seamColorHex = seamColorHex
        self.longitudinalSeamDivisions = longitudinalSeamDivisions
        self.transverseSeamDivisions = transverseSeamDivisions
        self.triangleIndices = triangleIndices
    }
}

public struct WingGateSignageSpec: Codable, Hashable, Sendable {
    public let text: String
    public let width: Double
    public let height: Double
    public let alongRatio: Double
    public let normalOffset: Double
    public let centerY: Double
    public let colorHex: String

    public init(
        text: String,
        width: Double,
        height: Double,
        alongRatio: Double,
        normalOffset: Double,
        centerY: Double,
        colorHex: String
    ) {
        self.text = text
        self.width = width
        self.height = height
        self.alongRatio = alongRatio
        self.normalOffset = normalOffset
        self.centerY = centerY
        self.colorHex = colorHex
    }
}

public struct VietnamFlagSpec: Codable, Hashable, Sendable {
    public let poleTopRadius: Double
    public let poleBottomRadius: Double
    public let poleHeight: Double
    public let poleAlongRatio: Double
    public let poleNormalOffset: Double
    public let poleColorHex: String
    public let flagWidth: Double
    public let flagHeight: Double
    public let flagAlongOffset: Double
    public let flagCenterY: Double
    public let backgroundHex: String
    public let starHex: String
    public let starOuterRadiusRatio: Double
    public let starInnerRadiusRatio: Double

    public init(
        poleTopRadius: Double,
        poleBottomRadius: Double,
        poleHeight: Double,
        poleAlongRatio: Double,
        poleNormalOffset: Double,
        poleColorHex: String,
        flagWidth: Double,
        flagHeight: Double,
        flagAlongOffset: Double,
        flagCenterY: Double,
        backgroundHex: String,
        starHex: String,
        starOuterRadiusRatio: Double,
        starInnerRadiusRatio: Double
    ) {
        self.poleTopRadius = poleTopRadius
        self.poleBottomRadius = poleBottomRadius
        self.poleHeight = poleHeight
        self.poleAlongRatio = poleAlongRatio
        self.poleNormalOffset = poleNormalOffset
        self.poleColorHex = poleColorHex
        self.flagWidth = flagWidth
        self.flagHeight = flagHeight
        self.flagAlongOffset = flagAlongOffset
        self.flagCenterY = flagCenterY
        self.backgroundHex = backgroundHex
        self.starHex = starHex
        self.starOuterRadiusRatio = starOuterRadiusRatio
        self.starInnerRadiusRatio = starInnerRadiusRatio
    }
}

public struct WingGateSlidingFenceSpec: Codable, Hashable, Sendable {
    public let startAlongRatio: Double
    public let endAlongRatio: Double
    public let normalOffset: Double
    public let height: Double
    public let depth: Double
    public let centerY: Double
    public let colorHex: String

    public init(
        startAlongRatio: Double,
        endAlongRatio: Double,
        normalOffset: Double,
        height: Double,
        depth: Double,
        centerY: Double,
        colorHex: String
    ) {
        self.startAlongRatio = startAlongRatio
        self.endAlongRatio = endAlongRatio
        self.normalOffset = normalOffset
        self.height = height
        self.depth = depth
        self.centerY = centerY
        self.colorHex = colorHex
    }
}

public struct WingGateDescriptor: Codable, Hashable, Sendable {
    public let gateID: String
    public let campus: CampusID
    public let baselineStart: MapPoint2D
    public let baselineEnd: MapPoint2D
    public let pillar: WingGateBoxSpec
    public let pillarHorizontalSeamCount: Int
    public let pillarSeamNormalOffset: Double
    public let pillarSeamColorHex: String
    public let plaque: WingGatePlaqueSpec
    public let lobbyGlass: WingGateBoxSpec
    public let lobbyDivider: WingGateBoxSpec
    public let canopy: WingCanopySpec
    public let signage: WingGateSignageSpec
    public let flag: VietnamFlagSpec
    public let slidingGate: WingGateSlidingFenceSpec

    public init(
        gateID: String,
        campus: CampusID,
        baselineStart: MapPoint2D,
        baselineEnd: MapPoint2D,
        pillar: WingGateBoxSpec,
        pillarHorizontalSeamCount: Int,
        pillarSeamNormalOffset: Double,
        pillarSeamColorHex: String,
        plaque: WingGatePlaqueSpec,
        lobbyGlass: WingGateBoxSpec,
        lobbyDivider: WingGateBoxSpec,
        canopy: WingCanopySpec,
        signage: WingGateSignageSpec,
        flag: VietnamFlagSpec,
        slidingGate: WingGateSlidingFenceSpec
    ) {
        self.gateID = gateID
        self.campus = campus
        self.baselineStart = baselineStart
        self.baselineEnd = baselineEnd
        self.pillar = pillar
        self.pillarHorizontalSeamCount = pillarHorizontalSeamCount
        self.pillarSeamNormalOffset = pillarSeamNormalOffset
        self.pillarSeamColorHex = pillarSeamColorHex
        self.plaque = plaque
        self.lobbyGlass = lobbyGlass
        self.lobbyDivider = lobbyDivider
        self.canopy = canopy
        self.signage = signage
        self.flag = flag
        self.slidingGate = slidingGate
    }

    public var baselineLength: Double {
        baselineStart.distance(to: baselineEnd)
    }

    public var unitTangent2D: MapPoint2D {
        let length = baselineLength
        guard length > 0 else { return MapPoint2D(x: 1, y: 0) }
        return MapPoint2D(
            x: (baselineEnd.x - baselineStart.x) / length,
            y: (baselineEnd.y - baselineStart.y) / length
        )
    }

    public var unitNormal2D: MapPoint2D {
        let u = unitTangent2D
        return MapPoint2D(x: -u.y, y: u.x)
    }

    public var structureYawRadians: Double {
        let u = unitTangent2D
        return atan2(u.x, u.y) - (.pi / 2.0)
    }

    public var frontFaceYawRadians: Double {
        let n = unitNormal2D
        return atan2(n.x, n.y)
    }

    public func point2D(alongRatio t: Double, normalOffset o: Double) -> MapPoint2D {
        let u = unitTangent2D
        let n = unitNormal2D
        let l = baselineLength
        return MapPoint2D(
            x: baselineStart.x + u.x * l * t + n.x * o,
            y: baselineStart.y + u.y * l * t + n.y * o
        )
    }

    public func worldPoint(
        alongRatio t: Double,
        normalOffset o: Double,
        elevation y: Double,
        in viewBox: MapViewBox
    ) -> MapPoint3D {
        viewBox.worldPosition(for: point2D(alongRatio: t, normalOffset: o), elevation: y)
    }

    public func canopyWorldVertices(in viewBox: MapViewBox) -> [MapPoint3D] {
        let r1 = point2D(alongRatio: canopy.rootAlongRatio, normalOffset: canopy.rootInnerOffset)
        let r2 = point2D(alongRatio: canopy.rootAlongRatio, normalOffset: canopy.rootOuterOffset)
        let tip = point2D(alongRatio: canopy.tipAlongRatio, normalOffset: canopy.tipOffset)
        return [
            viewBox.worldPosition(for: r1, elevation: canopy.rootBottomY),
            viewBox.worldPosition(for: r2, elevation: canopy.rootBottomY),
            viewBox.worldPosition(for: tip, elevation: canopy.tipBottomY),
            viewBox.worldPosition(for: r1, elevation: canopy.topY),
            viewBox.worldPosition(for: r2, elevation: canopy.topY),
            viewBox.worldPosition(for: tip, elevation: canopy.topY),
        ]
    }

    public func canopyUndersideSeams(in viewBox: MapViewBox) -> [MapLineSegment3D] {
        let r1 = viewBox.worldPosition(for: point2D(alongRatio: canopy.rootAlongRatio, normalOffset: canopy.rootInnerOffset))
        let r2 = viewBox.worldPosition(for: point2D(alongRatio: canopy.rootAlongRatio, normalOffset: canopy.rootOuterOffset))
        let tip = viewBox.worldPosition(for: point2D(alongRatio: canopy.tipAlongRatio, normalOffset: canopy.tipOffset))
        let rootY = canopy.rootBottomY - 0.05
        let tipY = canopy.tipBottomY - 0.05
        let deltaY = tipY - rootY

        var segments: [MapLineSegment3D] = []
        for k in 1..<canopy.longitudinalSeamDivisions {
            let f = Double(k) / Double(canopy.longitudinalSeamDivisions)
            let start = MapPoint3D(
                x: r1.x + (r2.x - r1.x) * f,
                y: rootY,
                z: r1.z + (r2.z - r1.z) * f
            )
            let end = MapPoint3D(x: tip.x, y: tipY, z: tip.z)
            segments.append(MapLineSegment3D(start: start, end: end))
        }
        for k in 1..<canopy.transverseSeamDivisions {
            let f = Double(k) / Double(canopy.transverseSeamDivisions)
            let y = rootY + deltaY * f
            let start = MapPoint3D(
                x: r1.x + (tip.x - r1.x) * f,
                y: y,
                z: r1.z + (tip.z - r1.z) * f
            )
            let end = MapPoint3D(
                x: r2.x + (tip.x - r2.x) * f,
                y: y,
                z: r2.z + (tip.z - r2.z) * f
            )
            segments.append(MapLineSegment3D(start: start, end: end))
        }
        return segments
    }
}

public struct SweptWingPairSpec: Codable, Hashable, Sendable {
    public let rootChord: Double
    public let tipChord: Double
    public let halfSpan: Double
    public let sweep: Double
    public let thickness: Double
    public let rootX: Double
    public let baseY: Double

    public init(
        rootChord: Double,
        tipChord: Double,
        halfSpan: Double,
        sweep: Double,
        thickness: Double,
        rootX: Double,
        baseY: Double
    ) {
        self.rootChord = rootChord
        self.tipChord = tipChord
        self.halfSpan = halfSpan
        self.sweep = sweep
        self.thickness = thickness
        self.rootX = rootX
        self.baseY = baseY
    }

    public var planformPolygon: [MapPoint2D] {
        [
            MapPoint2D(x: 0.0, y: 0.0),
            MapPoint2D(x: rootChord, y: 0.0),
            MapPoint2D(x: sweep + tipChord, y: halfSpan),
            MapPoint2D(x: sweep, y: halfSpan),
        ]
    }
}

public struct Yak40EnginePodSpec: Codable, Hashable, Sendable {
    public let frontRadius: Double
    public let rearRadius: Double
    public let length: Double
    public let localX: Double
    public let localY: Double
    public let lateralOffsetZ: Double
    public let pylonSize: MapPoint3D
    public let pylonLateralOffsetZ: Double
    public let colorHex: String

    public init(
        frontRadius: Double,
        rearRadius: Double,
        length: Double,
        localX: Double,
        localY: Double,
        lateralOffsetZ: Double,
        pylonSize: MapPoint3D,
        pylonLateralOffsetZ: Double,
        colorHex: String
    ) {
        self.frontRadius = frontRadius
        self.rearRadius = rearRadius
        self.length = length
        self.localX = localX
        self.localY = localY
        self.lateralOffsetZ = lateralOffsetZ
        self.pylonSize = pylonSize
        self.pylonLateralOffsetZ = pylonLateralOffsetZ
        self.colorHex = colorHex
    }
}

public struct Yak40LandingGearSpec: Codable, Hashable, Sendable {
    public let strutRadius: Double
    public let strutHeight: Double
    public let strutCenterY: Double
    public let wheelRadius: Double
    public let wheelWidth: Double
    public let wheelCenterY: Double
    public let localMountPoints: [MapPoint2D]
    public let strutColorHex: String
    public let tireColorHex: String

    public init(
        strutRadius: Double,
        strutHeight: Double,
        strutCenterY: Double,
        wheelRadius: Double,
        wheelWidth: Double,
        wheelCenterY: Double,
        localMountPoints: [MapPoint2D],
        strutColorHex: String,
        tireColorHex: String
    ) {
        self.strutRadius = strutRadius
        self.strutHeight = strutHeight
        self.strutCenterY = strutCenterY
        self.wheelRadius = wheelRadius
        self.wheelWidth = wheelWidth
        self.wheelCenterY = wheelCenterY
        self.localMountPoints = localMountPoints
        self.strutColorHex = strutColorHex
        self.tireColorHex = tireColorHex
    }
}

public struct Yak40Descriptor: Codable, Hashable, Sendable {
    public let buildingID: String
    public let campus: CampusID
    public let anchor2D: MapPoint2D
    public let scale: Double
    public let icon2DPosition: MapPoint2D
    public let icon2DScale: Double
    public let parkingPin2D: MapPoint2D
    public let parkingPin3D: MapPoint2D
    public let parkingPinElevation: Double
    public let fuselageLength: Double
    public let fuselageRadius: Double
    public let fuselageCenterY: Double
    public let fuselageColorHex: String
    public let stripeColorHex: String
    public let windowColorHex: String
    public let noseScale: MapPoint3D
    public let noseLocalPosition: MapPoint3D
    public let cockpitSize: MapPoint3D
    public let cockpitLocalPosition: MapPoint3D
    public let cockpitRotationZRadians: Double
    public let cockpitColorHex: String
    public let tailConeFrontRadius: Double
    public let tailConeRearRadius: Double
    public let tailConeLength: Double
    public let tailConeLocalPosition: MapPoint3D
    public let mainWings: SweptWingPairSpec
    public let verticalFinProfile: [MapPoint2D]
    public let verticalFinThickness: Double
    public let verticalFinLocalOrigin: MapPoint3D
    public let horizontalStabilizers: SweptWingPairSpec
    public let tailLogoWidth: Double
    public let tailLogoHeight: Double
    public let tailLogoLocalX: Double
    public let tailLogoLocalY: Double
    public let tailLogoLateralOffsetZ: Double
    public let tailLogoTintHex: String
    public let sideEngines: Yak40EnginePodSpec
    public let centerEngineIntakeSize: MapPoint3D
    public let centerEngineIntakePosition: MapPoint3D
    public let tailExhaustRadius: Double
    public let tailExhaustLength: Double
    public let tailExhaustPosition: MapPoint3D
    public let landingGear: Yak40LandingGearSpec

    public init(
        buildingID: String,
        campus: CampusID,
        anchor2D: MapPoint2D,
        scale: Double,
        icon2DPosition: MapPoint2D,
        icon2DScale: Double,
        parkingPin2D: MapPoint2D,
        parkingPin3D: MapPoint2D,
        parkingPinElevation: Double,
        fuselageLength: Double,
        fuselageRadius: Double,
        fuselageCenterY: Double,
        fuselageColorHex: String,
        stripeColorHex: String,
        windowColorHex: String,
        noseScale: MapPoint3D,
        noseLocalPosition: MapPoint3D,
        cockpitSize: MapPoint3D,
        cockpitLocalPosition: MapPoint3D,
        cockpitRotationZRadians: Double,
        cockpitColorHex: String,
        tailConeFrontRadius: Double,
        tailConeRearRadius: Double,
        tailConeLength: Double,
        tailConeLocalPosition: MapPoint3D,
        mainWings: SweptWingPairSpec,
        verticalFinProfile: [MapPoint2D],
        verticalFinThickness: Double,
        verticalFinLocalOrigin: MapPoint3D,
        horizontalStabilizers: SweptWingPairSpec,
        tailLogoWidth: Double,
        tailLogoHeight: Double,
        tailLogoLocalX: Double,
        tailLogoLocalY: Double,
        tailLogoLateralOffsetZ: Double,
        tailLogoTintHex: String,
        sideEngines: Yak40EnginePodSpec,
        centerEngineIntakeSize: MapPoint3D,
        centerEngineIntakePosition: MapPoint3D,
        tailExhaustRadius: Double,
        tailExhaustLength: Double,
        tailExhaustPosition: MapPoint3D,
        landingGear: Yak40LandingGearSpec
    ) {
        self.buildingID = buildingID
        self.campus = campus
        self.anchor2D = anchor2D
        self.scale = scale
        self.icon2DPosition = icon2DPosition
        self.icon2DScale = icon2DScale
        self.parkingPin2D = parkingPin2D
        self.parkingPin3D = parkingPin3D
        self.parkingPinElevation = parkingPinElevation
        self.fuselageLength = fuselageLength
        self.fuselageRadius = fuselageRadius
        self.fuselageCenterY = fuselageCenterY
        self.fuselageColorHex = fuselageColorHex
        self.stripeColorHex = stripeColorHex
        self.windowColorHex = windowColorHex
        self.noseScale = noseScale
        self.noseLocalPosition = noseLocalPosition
        self.cockpitSize = cockpitSize
        self.cockpitLocalPosition = cockpitLocalPosition
        self.cockpitRotationZRadians = cockpitRotationZRadians
        self.cockpitColorHex = cockpitColorHex
        self.tailConeFrontRadius = tailConeFrontRadius
        self.tailConeRearRadius = tailConeRearRadius
        self.tailConeLength = tailConeLength
        self.tailConeLocalPosition = tailConeLocalPosition
        self.mainWings = mainWings
        self.verticalFinProfile = verticalFinProfile
        self.verticalFinThickness = verticalFinThickness
        self.verticalFinLocalOrigin = verticalFinLocalOrigin
        self.horizontalStabilizers = horizontalStabilizers
        self.tailLogoWidth = tailLogoWidth
        self.tailLogoHeight = tailLogoHeight
        self.tailLogoLocalX = tailLogoLocalX
        self.tailLogoLocalY = tailLogoLocalY
        self.tailLogoLateralOffsetZ = tailLogoLateralOffsetZ
        self.tailLogoTintHex = tailLogoTintHex
        self.sideEngines = sideEngines
        self.centerEngineIntakeSize = centerEngineIntakeSize
        self.centerEngineIntakePosition = centerEngineIntakePosition
        self.tailExhaustRadius = tailExhaustRadius
        self.tailExhaustLength = tailExhaustLength
        self.tailExhaustPosition = tailExhaustPosition
        self.landingGear = landingGear
    }

    public func worldAnchor(in viewBox: MapViewBox) -> MapPoint3D {
        viewBox.worldPosition(for: anchor2D, elevation: 0.0)
    }

    public static func parkingBayStripes(for polygon: [MapPoint2D]) -> [MapLineSegment2D] {
        guard polygon.count >= 3 else { return [] }
        let x0 = polygon[0].x
        let y0 = polygon[0].y
        let x1 = polygon[1].x
        let y1 = polygon[2].y

        var stripes: [MapLineSegment2D] = []
        var x = x0 + 8.0
        while x < x1 - 4.0 {
            stripes.append(
                MapLineSegment2D(
                    start: MapPoint2D(x: x, y: y0 + 6.0),
                    end: MapPoint2D(x: x, y: y0 + 36.0)
                )
            )
            stripes.append(
                MapLineSegment2D(
                    start: MapPoint2D(x: x, y: y1 - 36.0),
                    end: MapPoint2D(x: x, y: y1 - 6.0)
                )
            )
            x += 9.0
        }
        return stripes
    }
}

public struct CampusCameraDefaults: Codable, Hashable, Sendable {
    public let fieldOfViewDegrees: Double
    public let nearClip: Double
    public let farClip: Double
    public let maxPolarAngleRadians: Double
    public let minDistance: Double
    public let homeDistanceMultiplier: Double
    public let portraitMaxScale: Double
    public let maxDistanceMultiplier: Double
    public let homeTargetZOffsetRatio: Double
    public let homePositionRatios: MapPoint3D
    public let routeCameraTilt: Double
    public let lodFarRatio: Double
    public let lodMidRatio: Double

    public static let standard = CampusCameraDefaults(
        fieldOfViewDegrees: 36.0,
        nearClip: 1.0,
        farClip: 6000.0,
        maxPolarAngleRadians: 1.32,
        minDistance: 45.0,
        homeDistanceMultiplier: 1.3,
        portraitMaxScale: 1.9,
        maxDistanceMultiplier: 2.2,
        homeTargetZOffsetRatio: 0.05,
        homePositionRatios: MapPoint3D(x: -0.12, y: 0.78, z: 0.66),
        routeCameraTilt: 1.6,
        lodFarRatio: 0.8,
        lodMidRatio: 0.5
    )

    public func homeDistance(for viewBox: MapViewBox, aspectRatio: Double = 1.0) -> Double {
        var distance = viewBox.maxSpan * homeDistanceMultiplier
        if aspectRatio > 0 && aspectRatio < 1.0 {
            distance *= min(portraitMaxScale, 0.95 / aspectRatio)
        }
        return distance
    }
}

public struct MapScenePalette: Codable, Hashable, Sendable {
    public let skyTopHex: String
    public let skyHorizonHex: String
    public let groundPlaneHex: String
    public let campusPadHex: String
    public let campusOutlineHex: String
    public let roadHex: String
    public let greenZoneHex: String
    public let buildingRoofHex: String
    public let buildingTerraceHex: String
    public let buildingWallHex: String
    public let auditoriumWallHex: String
    public let selectedGoldHex: String
    public let selectedWallHex: String
    public let radarBodyHex: String
    public let radarDomeHex: String
    public let parapetHex: String
    public let columnHex: String
    public let walkingRouteHex: String
    public let walkingRouteAccentHex: String

    public static let daylight = MapScenePalette(
        skyTopHex: "#a9c9ee",
        skyHorizonHex: "#eef3f9",
        groundPlaneHex: "#e6ebe9",
        campusPadHex: "#f5f3ed",
        campusOutlineHex: "#acb9b6",
        roadHex: "#ccd5d6",
        greenZoneHex: "#86bba1",
        buildingRoofHex: "#6085a1",
        buildingTerraceHex: "#89a7bd",
        buildingWallHex: "#f8f6ee",
        auditoriumWallHex: "#526f8c",
        selectedGoldHex: "#ffbe51",
        selectedWallHex: "#935319",
        radarBodyHex: "#7c9ba9",
        radarDomeHex: "#dbe8eb",
        parapetHex: "#d9e0dd",
        columnHex: "#bbc8cc",
        walkingRouteHex: "#dc5016",
        walkingRouteAccentHex: "#ffe0b5"
    )

    public static let obsidianDark = MapScenePalette(
        skyTopHex: "#0b0d10",
        skyHorizonHex: "#13161b",
        groundPlaneHex: "#131e28",
        campusPadHex: "#25313b",
        campusOutlineHex: "#445866",
        roadHex: "#354653",
        greenZoneHex: "#386958",
        buildingRoofHex: "#446987",
        buildingTerraceHex: "#527f97",
        buildingWallHex: "#34485b",
        auditoriumWallHex: "#37546d",
        selectedGoldHex: "#f2b455",
        selectedWallHex: "#bb843a",
        radarBodyHex: "#456777",
        radarDomeHex: "#98b9c7",
        parapetHex: "#658499",
        columnHex: "#8298a5",
        walkingRouteHex: "#ff913f",
        walkingRouteAccentHex: "#ffe0b5"
    )
}

public enum LandmarkDescriptors: Sendable {
    public static let wingGate = WingGateDescriptor(
        gateID: "cong-nvt",
        campus: .cs1,
        baselineStart: MapPoint2D(x: 464.0, y: 627.5),
        baselineEnd: MapPoint2D(x: 541.5, y: 676.0),
        pillar: WingGateBoxSpec(
            width: 11.0,
            height: 13.0,
            depth: 7.0,
            alongRatio: 0.09,
            normalOffset: 1.5,
            centerY: 6.5,
            colorHex: "#cdd3db"
        ),
        pillarHorizontalSeamCount: 3,
        pillarSeamNormalOffset: 5.05,
        pillarSeamColorHex: "#9aa2ae",
        plaque: WingGatePlaqueSpec(
            width: 10.0,
            height: 7.6,
            alongRatio: 0.09,
            normalOffset: 5.1,
            centerY: 5.4,
            addressLines: ["104 Nguyễn Văn Trỗi,", "P. Phú Nhuận, Tp. HCM"],
            tintHex: "#1f2f63"
        ),
        lobbyGlass: WingGateBoxSpec(
            width: 12.0,
            height: 8.0,
            depth: 5.0,
            alongRatio: 0.24,
            normalOffset: 0.0,
            centerY: 4.0,
            colorHex: "#9fc9cf",
            opacity: 0.7
        ),
        lobbyDivider: WingGateBoxSpec(
            width: 0.6,
            height: 8.0,
            depth: 5.2,
            alongRatio: 0.305,
            normalOffset: 0.0,
            centerY: 4.0,
            colorHex: "#cdd3db"
        ),
        canopy: WingCanopySpec(
            rootAlongRatio: 0.03,
            tipAlongRatio: 1.03,
            rootInnerOffset: -5.0,
            rootOuterOffset: 9.5,
            tipOffset: 2.2,
            rootBottomY: 7.8,
            tipBottomY: 12.8,
            topY: 13.2,
            colorHex: "#d8dde3",
            seamColorHex: "#8d95a3",
            longitudinalSeamDivisions: 8,
            transverseSeamDivisions: 5,
            triangleIndices: [
                [0, 2, 1],
                [3, 4, 5],
                [0, 1, 4],
                [0, 4, 3],
                [1, 2, 5],
                [1, 5, 4],
                [2, 0, 3],
                [2, 3, 5],
            ]
        ),
        signage: WingGateSignageSpec(
            text: "HỌC VIỆN HÀNG KHÔNG VIỆT NAM",
            width: 50.0,
            height: 3.9,
            alongRatio: 0.42,
            normalOffset: 1.5,
            centerY: 15.3,
            colorHex: "#2b3354"
        ),
        flag: VietnamFlagSpec(
            poleTopRadius: 0.3,
            poleBottomRadius: 0.35,
            poleHeight: 30.0,
            poleAlongRatio: 0.2,
            poleNormalOffset: -9.0,
            poleColorHex: "#cdd3db",
            flagWidth: 7.5,
            flagHeight: 5.0,
            flagAlongOffset: 3.9,
            flagCenterY: 27.3,
            backgroundHex: "#da251d",
            starHex: "#ffde00",
            starOuterRadiusRatio: 32.0 / 150.0,
            starInnerRadiusRatio: 13.0 / 150.0
        ),
        slidingGate: WingGateSlidingFenceSpec(
            startAlongRatio: 0.15,
            endAlongRatio: 0.97,
            normalOffset: 0.0,
            height: 3.0,
            depth: 0.7,
            centerY: 1.5,
            colorHex: "#3f4553"
        )
    )

    public static let yak40 = Yak40Descriptor(
        buildingID: "parking",
        campus: .cs2,
        anchor2D: MapPoint2D(x: 381.0, y: 1125.0),
        scale: 1.25,
        icon2DPosition: MapPoint2D(x: 395.0, y: 1112.0),
        icon2DScale: 1.1,
        parkingPin2D: MapPoint2D(x: 185.0, y: 1080.0),
        parkingPin3D: MapPoint2D(x: 190.0, y: 1082.0),
        parkingPinElevation: 3.0,
        fuselageLength: 30.0,
        fuselageRadius: 2.7,
        fuselageCenterY: 4.2,
        fuselageColorHex: "#f4f6f9",
        stripeColorHex: "#22346e",
        windowColorHex: "#2a3140",
        noseScale: MapPoint3D(x: 1.0, y: 1.9, z: 1.0),
        noseLocalPosition: MapPoint3D(x: -15.0, y: 4.2, z: 0.0),
        cockpitSize: MapPoint3D(x: 2.2, y: 1.0, z: 3.0),
        cockpitLocalPosition: MapPoint3D(x: -17.4, y: 5.7, z: 0.0),
        cockpitRotationZRadians: 0.5,
        cockpitColorHex: "#30343c",
        tailConeFrontRadius: 2.7,
        tailConeRearRadius: 1.1,
        tailConeLength: 9.0,
        tailConeLocalPosition: MapPoint3D(x: 19.5, y: 4.7, z: 0.0),
        mainWings: SweptWingPairSpec(
            rootChord: 7.5,
            tipChord: 3.2,
            halfSpan: 24.0,
            sweep: 2.2,
            thickness: 0.6,
            rootX: -3.5,
            baseY: 2.4
        ),
        verticalFinProfile: [
            MapPoint2D(x: 0.0, y: 0.0),
            MapPoint2D(x: 8.0, y: 0.0),
            MapPoint2D(x: 10.0, y: 8.5),
            MapPoint2D(x: 6.0, y: 8.5),
        ],
        verticalFinThickness: 0.7,
        verticalFinLocalOrigin: MapPoint3D(x: 13.0, y: 6.5, z: -0.35),
        horizontalStabilizers: SweptWingPairSpec(
            rootChord: 4.0,
            tipChord: 2.0,
            halfSpan: 7.5,
            sweep: 1.4,
            thickness: 0.45,
            rootX: 19.8,
            baseY: 15.0
        ),
        tailLogoWidth: 6.4,
        tailLogoHeight: 3.6,
        tailLogoLocalX: 18.6,
        tailLogoLocalY: 10.9,
        tailLogoLateralOffsetZ: 0.4,
        tailLogoTintHex: "#22346e",
        sideEngines: Yak40EnginePodSpec(
            frontRadius: 1.25,
            rearRadius: 1.1,
            length: 6.5,
            localX: 16.0,
            localY: 5.3,
            lateralOffsetZ: 3.9,
            pylonSize: MapPoint3D(x: 2.5, y: 0.5, z: 1.4),
            pylonLateralOffsetZ: 3.0,
            colorHex: "#b9c0cb"
        ),
        centerEngineIntakeSize: MapPoint3D(x: 5.0, y: 1.5, z: 2.2),
        centerEngineIntakePosition: MapPoint3D(x: 11.8, y: 7.4, z: 0.0),
        tailExhaustRadius: 1.1,
        tailExhaustLength: 1.2,
        tailExhaustPosition: MapPoint3D(x: 24.2, y: 4.8, z: 0.0),
        landingGear: Yak40LandingGearSpec(
            strutRadius: 0.25,
            strutHeight: 1.5,
            strutCenterY: 1.35,
            wheelRadius: 0.7,
            wheelWidth: 0.6,
            wheelCenterY: 0.7,
            localMountPoints: [
                MapPoint2D(x: -13.0, y: 0.0),
                MapPoint2D(x: 1.0, y: 2.6),
                MapPoint2D(x: 1.0, y: -2.6),
            ],
            strutColorHex: "#b9c0cb",
            tireColorHex: "#30343c"
        )
    )
}
