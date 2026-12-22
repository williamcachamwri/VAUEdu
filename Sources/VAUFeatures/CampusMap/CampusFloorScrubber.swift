import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUMapEngine

public struct CampusFloorScrubber: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var controller: CampusMapController
    private let language: AppLanguage

    @State private var tickCount = 0
    @State private var lastDraggedLevel: Int?

    public init(controller: CampusMapController, language: AppLanguage = .vi) {
        self.controller = controller
        self.language = language
    }

    public var body: some View {
        let levels = controller.availableFloorScrubberLevels
        if levels.count > 1 {
            // Order floors top-to-bottom (highest floor at top, Ground at bottom) to mirror building elevation.
            let orderedStops: [Int?] = [nil] + levels.reversed().map { Optional($0) }
            let rowHeight: CGFloat = 34
            let activeFloor = controller.activeFloorLevel

            Group {
                VStack(spacing: 2) {
                    ForEach(Array(orderedStops.enumerated()), id: \.offset) { _, floorOption in
                        let isSelected = (floorOption == nil && activeFloor == nil)
                            || (floorOption != nil && activeFloor == floorOption)

                        Button {
                            selectFloorStop(floorOption)
                        } label: {
                            Text(shortLabel(for: floorOption))
                                .vauTextStyle(.code)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .allowsTightening(true)
                                .foregroundStyle(isSelected ? palette.signInk : palette.primaryInk)
                                .frame(width: 44, height: rowHeight)
                                .background(
                                    isSelected ? palette.signFill : Color.clear,
                                    in: .rect(cornerRadius: 8)
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(accessibilityLabel(for: floorOption))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .background(palette.surface, in: .rect(cornerRadius: 14))
                .shadow(color: .black.opacity(0.13), radius: 6, y: 3)
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            let stride = rowHeight + 2
                            let index = Int(((value.location.y - 6) / stride).rounded(.down))
                            guard orderedStops.indices.contains(index) else { return }
                            let target = orderedStops[index]
                            if target != lastDraggedLevel {
                                lastDraggedLevel = target
                                selectFloorStop(target)
                            }
                        }
                        .onEnded { _ in
                            lastDraggedLevel = nil
                        }
                )
            }
            .vauSensoryFeedback(trigger: tickCount, style: .selection)
        }
    }

    private func selectFloorStop(_ floor: Int?) {
        guard floor != controller.activeFloorLevel || (floor == nil && controller.manualFloorLevel != nil) else {
            return
        }
        tickCount += 1
        withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
            controller.setManualFloor(floor)
        }
    }

    private func shortLabel(for floor: Int?) -> String {
        guard let floor else {
            return language == .en ? "All" : "Tất"
        }
        if floor == 0 {
            return language == .en ? "G" : "Trệt"
        }
        return "L\(floor)"
    }

    private func accessibilityLabel(for floor: Int?) -> String {
        guard let floor else {
            return L10n.string("map.all_floors", language: language)
        }
        if floor == 0 {
            return L10n.string("map.floor_ground", language: language)
        }
        return L10n.string("map.floor_level", language: language, arguments: ["level": "\(floor)"])
    }
}
