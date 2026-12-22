import Foundation
import os
import SceneKit
import SwiftUI
import UIKit
import VAUDesignSystem
import VAUMapEngine

struct SceneKitCampusView: UIViewRepresentable {
    let controller: CampusMapController
    let palette: VAUColorTokens

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.preferredFramesPerSecond = 120
        scnView.antialiasingMode = .multisampling4X
        scnView.autoenablesDefaultLighting = false
        scnView.allowsCameraControl = true
        scnView.defaultCameraController.interactionMode = .orbitTurntable
        scnView.defaultCameraController.inertiaEnabled = true
        scnView.defaultCameraController.maximumVerticalAngle = 78
        scnView.defaultCameraController.minimumVerticalAngle = 14
        scnView.rendersContinuously = false

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        scnView.addGestureRecognizer(tap)

        context.coordinator.attach(scnView: scnView)
        context.coordinator.sync(
            controller: controller,
            isDark: palette.isDark,
            reduceMotion: context.environment.accessibilityReduceMotion
        )
        return scnView
    }

    func updateUIView(_ scnView: SCNView, context: Context) {
        context.coordinator.controller = controller
        context.coordinator.sync(
            controller: controller,
            isDark: palette.isDark,
            reduceMotion: context.environment.accessibilityReduceMotion
        )
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let logger = Logger(
            subsystem: "com.vinhkhang.vau.edu",
            category: "SceneKitCampusView"
        )

        var controller: CampusMapController

        private weak var scnView: SCNView?
        private var sceneIndex: CampusSceneIndex?
        private var cameraNode: SCNNode?
        private var renderedCampus: CampusID?
        private var renderedIsDark: Bool?
        private var lastVisibilityKey: String = ""
        private var lastSelectionID: String?
        private var lastRoute: WalkingRoute?

        init(controller: CampusMapController) {
            self.controller = controller
        }

        func attach(scnView: SCNView) {
            self.scnView = scnView
        }

        func sync(
            controller: CampusMapController,
            isDark: Bool,
            reduceMotion: Bool
        ) {
            guard let scnView else { return }
            let mapPalette: MapScenePalette = isDark ? .obsidianDark : .daylight

            if renderedCampus != controller.selectedCampus || sceneIndex == nil {
                rebuildScene(
                    for: controller.selectedCampus,
                    in: scnView,
                    palette: mapPalette,
                    isDark: isDark
                )
            } else if renderedIsDark != isDark,
                      let scene = scnView.scene,
                      let index = sceneIndex
            {
                renderedIsDark = isDark
                CampusSceneBuilder.applyPalette(mapPalette, isDark: isDark, to: scene, index: index)
                lastVisibilityKey = ""
                lastRoute = nil
            }

            guard let index = sceneIndex else { return }

            let visibilityKey = [
                controller.selectedCampus.rawValue,
                controller.selection?.id ?? "none",
                controller.activeFloorLevel.map(String.init) ?? "all",
                controller.floorPlanRooms.map(\.id).joined(separator: ","),
                isDark ? "dark" : "light",
            ].joined(separator: "|")

            if visibilityKey != lastVisibilityKey {
                let shouldAnimate = !lastVisibilityKey.isEmpty && !reduceMotion
                lastVisibilityKey = visibilityKey
                CampusSceneBuilder.applyFloorVisibility(
                    controller: controller,
                    index: index,
                    palette: mapPalette,
                    animated: shouldAnimate
                )
            }

            if lastRoute != controller.activeRoute {
                lastRoute = controller.activeRoute
                CampusRouteAnimator.renderRoute(
                    controller.activeRoute,
                    in: index.routeContainerNode,
                    campus: controller.selectedCampus,
                    palette: mapPalette,
                    reduceMotion: reduceMotion
                )
            }

            let currentSelectionID = controller.selection?.id
            if currentSelectionID != lastSelectionID {
                lastSelectionID = currentSelectionID
                if let selection = controller.selection {
                    focusCamera(
                        on: selection,
                        viewBox: index.viewBox,
                        in: scnView,
                        animated: !reduceMotion
                    )
                }
            }
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let scnView else { return }
            let location = recognizer.location(in: scnView)
            let hits = scnView.hitTest(
                location,
                options: [.searchMode: SCNHitTestSearchMode.closest.rawValue]
            )

            for hit in hits {
                if let entityID = extractEntityID(from: hit.node) {
                    controller.selectEntity(id: entityID)
                    return
                }
            }

            if controller.selection != nil {
                controller.clearSelection()
            }
        }

        private func rebuildScene(
            for campus: CampusID,
            in scnView: SCNView,
            palette: MapScenePalette,
            isDark: Bool
        ) {
            let built = CampusSceneBuilder.buildScene(
                campus: campus,
                palette: palette,
                isDark: isDark
            )
            let cameraDefaults = CampusCameraDefaults.standard
            let camera = SCNCamera()
            camera.fieldOfView = CGFloat(cameraDefaults.fieldOfViewDegrees)
            camera.zNear = cameraDefaults.nearClip
            camera.zFar = cameraDefaults.farClip

            let camNode = SCNNode()
            camNode.name = "campus-main-camera"
            camNode.camera = camera

            let aspect = scnView.bounds.height > 0
                ? Double(scnView.bounds.width / scnView.bounds.height)
                : 0.48
            let distance = cameraDefaults.homeDistance(for: built.index.viewBox, aspectRatio: aspect)
            let targetZ = Float(built.index.viewBox.maxSpan * cameraDefaults.homeTargetZOffsetRatio)
            let target = SCNVector3(0, 0, targetZ)

            camNode.position = SCNVector3(
                Float(distance * cameraDefaults.homePositionRatios.x),
                Float(distance * cameraDefaults.homePositionRatios.y),
                targetZ + Float(distance * cameraDefaults.homePositionRatios.z)
            )
            camNode.look(at: target)
            built.scene.rootNode.addChildNode(camNode)

            scnView.scene = built.scene
            scnView.pointOfView = camNode
            scnView.defaultCameraController.target = target

            sceneIndex = built.index
            cameraNode = camNode
            renderedCampus = campus
            renderedIsDark = isDark
            lastVisibilityKey = ""
            lastSelectionID = nil
            lastRoute = nil

            Self.logger.debug("Built native SceneKit campus scene for \(campus.rawValue, privacy: .public)")
        }

        private func focusCamera(
            on selection: MapSelection,
            viewBox: MapViewBox,
            in scnView: SCNView,
            animated: Bool
        ) {
            let targetPoint2D: MapPoint2D
            switch selection {
            case let .building(building):
                targetPoint2D = building.anchorPoint
            case let .room(room):
                if let pos = room.position {
                    targetPoint2D = pos
                } else if let building = CampusCatalog.building(id: room.buildingID) {
                    targetPoint2D = building.anchorPoint
                } else {
                    return
                }
            case let .stair(stair):
                targetPoint2D = stair.effectivePosition
            case let .gate(gate):
                targetPoint2D = gate.position
            }

            let world = viewBox.worldPosition(for: targetPoint2D, elevation: 12.0)
            let target = SCNVector3(Float(world.x), Float(world.y), Float(world.z))

            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.45 : 0.0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scnView.defaultCameraController.target = target
            if let camNode = cameraNode {
                camNode.position = SCNVector3(
                    target.x - 40,
                    max(170, Float(viewBox.maxSpan * 0.45)),
                    target.z + 230
                )
                camNode.look(at: target)
            }
            SCNTransaction.commit()
        }

        private func extractEntityID(from node: SCNNode) -> String? {
            var cursor: SCNNode? = node
            while let current = cursor {
                if let name = current.name, name.hasPrefix("entity:") {
                    let parts = name.split(separator: ":", maxSplits: 2)
                    if parts.count == 3 {
                        return String(parts[2])
                    }
                }
                cursor = current.parent
            }
            return nil
        }
    }
}
