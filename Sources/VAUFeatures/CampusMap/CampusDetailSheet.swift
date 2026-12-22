import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUMapEngine

public struct CampusDetailSheet: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var controller: CampusMapController
    private let selection: MapSelection
    private let language: AppLanguage
    private let onOpenAppleMaps: (CampusGate) -> Void
    private let onDismiss: () -> Void

    @State private var selectionHapticTick = 0

    public init(
        controller: CampusMapController,
        selection: MapSelection,
        language: AppLanguage = .vi,
        onOpenAppleMaps: @escaping (CampusGate) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.controller = controller
        self.selection = selection
        self.language = language
        self.onOpenAppleMaps = onOpenAppleMaps
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                switch selection {
                case let .room(room):
                    roomDetailContent(room)
                case let .building(building):
                    buildingDetailContent(building)
                case let .stair(stair):
                    stairDetailContent(stair)
                case let .gate(gate):
                    gateDetailContent(gate)
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
        }
        .background(palette.canvas)
        .vauSensoryFeedback(trigger: selectionHapticTick, style: .selection)
    }

    @ViewBuilder
    private func roomDetailContent(_ room: CampusRoom) -> some View {
        let building = CampusCatalog.building(id: room.buildingID)
        let campusInfo = CampusCatalog.campus(room.campus)

        headerBar(
            code: room.code,
            tone: room.category == .lab ? .copper : .blue,
            title: room.name,
            subtitle: [
                language == .en ? room.floorDisplayEN : room.floorDisplayVI,
                building?.name,
                campusInfo.name,
            ]
            .compactMap { $0 }
            .joined(separator: " · ")
        )

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                StatusPill(
                    language == .en ? room.floorDisplayEN : room.floorDisplayVI,
                    tone: .neutral,
                    systemImage: "square.stack.3d.up",
                    compact: true
                )
                if let stairID = room.stairID {
                    Button {
                        if let stair = CampusCatalog.stair(code: stairID) {
                            selectionHapticTick += 1
                            controller.select(.stair(stair))
                        }
                    } label: {
                        StatusPill(
                            language == .en ? "Stair \(stairID)" : "Cầu thang \(stairID)",
                            tone: .warning,
                            systemImage: "stairs",
                            compact: true
                        )
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }

        if room.campus == .cs1 {
            cs1GateSwitcher
        }

        if let route = controller.activeRoute {
            routeSummaryCard(route)
        }

        if let hours = room.officeHours, !hours.isEmpty {
            ObsidianCard(
                padding: VAUSpacing.md,
                cornerRadius: VAURadius.control,
                elevated: true,
                borderColor: palette.accentCopper.opacity(0.32)
            ) {
                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Label(
                        L10n.string("map.office_hours", language: language),
                        systemImage: "clock"
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.accentCopper)

                    Text(hours)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.primaryInk)
                }
            }
        }

        if !room.services.isEmpty {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    Text(L10n.string("map.services", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)

                    ForEach(room.services, id: \.self) { service in
                        HStack(alignment: .top, spacing: VAUSpacing.xs) {
                            Image(systemName: "checkmark.circle")
                                .font(VAUType.footnote)
                                .foregroundStyle(palette.success)
                                .padding(.top, 2)
                            Text(service)
                                .vauTextStyle(.subheadline)
                                .foregroundStyle(palette.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }

        appleMapsButton(for: controller.currentOriginGate)
    }

    @ViewBuilder
    private func buildingDetailContent(_ building: CampusBuilding) -> some View {
        let campusInfo = CampusCatalog.campus(building.campus)
        let buildingRooms = CampusCatalog.rooms(inBuilding: building.id)
        let buildingStairs = building.stairIDs.compactMap { CampusCatalog.stair(code: $0) }

        headerBar(
            code: building.shortCode,
            tone: .copper,
            title: building.name,
            subtitle: "\(campusInfo.name) · \(building.scaleDescription)"
        )

        if !building.description.isEmpty {
            ObsidianCard {
                Text(building.description)
                    .vauTextStyle(.callout)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        if !building.availableFloors.isEmpty {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                SectionHeader(language == .en ? "Inspect Floors" : "Chọn tầng quan sát")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        floorChip(level: nil, active: controller.activeFloorLevel == nil)
                        ForEach(building.availableFloors, id: \.self) { level in
                            floorChip(level: level, active: controller.activeFloorLevel == level)
                        }
                    }
                }
            }
        }

        if !buildingStairs.isEmpty {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                SectionHeader(language == .en ? "Staircases" : "Cầu thang kết nối")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        ForEach(buildingStairs) { stair in
                            Button {
                                selectionHapticTick += 1
                                controller.select(.stair(stair))
                            } label: {
                                StatusPill(stair.code, tone: .warning, systemImage: "stairs")
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
            }
        }

        if !buildingRooms.isEmpty {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                SectionHeader(
                    language == .en ? "Rooms & Offices" : "Phòng ban & Phòng máy",
                    subtitle: "\(buildingRooms.count)"
                )
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(buildingRooms.enumerated()), id: \.element.id) { index, room in
                            if index > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            roomLinkRow(room)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func stairDetailContent(_ stair: CampusStaircase) -> some View {
        let building = CampusCatalog.building(id: stair.buildingID)
        let servedRooms = CampusCatalog.rooms(servedByStair: stair.code)

        headerBar(
            code: stair.code,
            tone: .warning,
            title: stair.name,
            subtitle: building?.name ?? stair.buildingID
        )

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                StatusPill(
                    stair.shaft.isIndoor
                        ? (language == .en ? "Indoor stair" : "Thang trong nhà")
                        : (language == .en ? "Outdoor stair" : "Thang ngoài trời"),
                    tone: .neutral,
                    compact: true
                )
                StatusPill(
                    language == .en ? "\(stair.shaft.servedFloors) levels" : "\(stair.shaft.servedFloors) tầng",
                    tone: .blue,
                    compact: true
                )
                if let building {
                    Button {
                        selectionHapticTick += 1
                        controller.select(.building(building))
                    } label: {
                        StatusPill(building.name, tone: .copper, compact: true)
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }

        if stair.campus == .cs1 {
            cs1GateSwitcher
        }

        if let route = controller.activeRoute {
            routeSummaryCard(route)
        }

        if !servedRooms.isEmpty {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                SectionHeader(
                    language == .en ? "Served Rooms" : "Các phòng di chuyển qua cầu thang này",
                    subtitle: "\(servedRooms.count)"
                )
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(servedRooms.enumerated()), id: \.element.id) { index, room in
                            if index > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            roomLinkRow(room)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func gateDetailContent(_ gate: CampusGate) -> some View {
        let campusInfo = CampusCatalog.campus(gate.campus)

        headerBar(
            code: gate.pinCode,
            tone: .success,
            title: gate.name,
            subtitle: campusInfo.address
        )

        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(gate.note)
                    .vauTextStyle(.callout)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(campusInfo.streetContext)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
            }
        }

        appleMapsButton(for: gate)
    }

    private func headerBar(
        code: String,
        tone: StatusPillTone,
        title: String,
        subtitle: String
    ) -> some View {
        HStack(alignment: .top, spacing: VAUSpacing.sm) {
            StatusPill(code, tone: tone)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(subtitle)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: VAUSpacing.xs)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.secondaryInk)
                    .frame(width: 30, height: 30)
                    .background(palette.elevatedSurface, in: Circle())
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityLabel(L10n.string("common.close", language: language))
        }
    }

    private var cs1GateSwitcher: some View {
        let gates = CampusCatalog.gates(in: .cs1)
        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            Text(L10n.string("map.route_from_gate", language: language))
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(palette.secondaryInk)

            HStack(spacing: VAUSpacing.xs) {
                ForEach(gates) { gate in
                    let selected = controller.currentOriginGateID == gate.id
                    let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    Button {
                        selectionHapticTick += 1
                        controller.selectOriginGate(gate.id)
                    } label: {
                        Text(gate.shortName)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(selected ? palette.accentBlue : palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .allowsTightening(true)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, VAUSpacing.xs)
                            .padding(.vertical, 9)
                            .background(selected ? palette.subtleBlueFill : palette.surface, in: shape)
                            .overlay {
                                shape.strokeBorder(
                                    selected ? palette.accentBlue.opacity(0.32) : palette.hairline,
                                    lineWidth: VAURadius.hairline
                                )
                            }
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private func routeSummaryCard(_ route: WalkingRoute) -> some View {
        let meters = Int(route.estimatedDistanceMeters.rounded())
        let etaText: String
        if route.estimatedWalkingSeconds >= 60 {
            let minutes = Int((Double(route.estimatedWalkingSeconds) / 60.0).rounded())
            etaText = language == .en ? "\(minutes) min" : "\(minutes) phút"
        } else {
            etaText = language == .en
                ? "\(route.estimatedWalkingSeconds) sec"
                : "\(route.estimatedWalkingSeconds) giây"
        }

        return ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.sm) {
                    Image(systemName: "figure.walk")
                        .font(VAUType.headline)
                        .foregroundStyle(palette.accentBlue)

                    Text("\(meters) m")
                        .vauTextStyle(.metric)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Text("·")
                        .foregroundStyle(palette.tertiaryInk)

                    Text(etaText)
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer()

                    StatusPill(
                        language == .en ? "Stair \(route.targetStairID)" : "Thang \(route.targetStairID)",
                        tone: .warning,
                        compact: true
                    )
                }

                if !route.steps.isEmpty {
                    ObsidianDivider()
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        ForEach(route.steps) { step in
                            HStack(alignment: .top, spacing: VAUSpacing.xs) {
                                Text("\(step.id + 1).")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.accentBlue)
                                    .frame(width: 20, alignment: .leading)

                                Text(language == .en ? step.instructionEN : step.instructionVI)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func floorChip(level: Int?, active: Bool) -> some View {
        let title: String = if let level {
            level == 0
                ? L10n.string("map.floor_ground", language: language)
                : L10n.string("map.floor_level", language: language, arguments: ["level": "\(level)"])
        } else {
            L10n.string("map.all_floors", language: language)
        }
        let shape = Capsule()

        return Button {
            selectionHapticTick += 1
            controller.setManualFloor(level)
        } label: {
            Text(title)
                .vauTextStyle(.footnoteMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .foregroundStyle(active ? palette.accentBlue : palette.secondaryInk)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, 7)
                .background(active ? palette.subtleBlueFill : palette.surface, in: shape)
                .overlay {
                    shape.strokeBorder(
                        active ? palette.accentBlue.opacity(0.32) : palette.hairline,
                        lineWidth: VAURadius.hairline
                    )
                }
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.obsidianPressable)
    }

    private func roomLinkRow(_ room: CampusRoom) -> some View {
        Button {
            selectionHapticTick += 1
            controller.select(.room(room))
        } label: {
            HStack(spacing: VAUSpacing.sm) {
                Text(room.code)
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.accentBlue)
                    .frame(minWidth: 52, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(room.name)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                    Text(language == .en ? room.floorDisplayEN : room.floorDisplayVI)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(VAUType.footnote)
                    .foregroundStyle(palette.tertiaryInk)
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func appleMapsButton(for gate: CampusGate) -> some View {
        Button {
            onOpenAppleMaps(gate)
        } label: {
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "map")
                    .font(VAUType.subheadline.weight(.semibold))
                Text(L10n.string("map.open_apple_maps", language: language))
                    .vauTextStyle(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
            }
            .foregroundStyle(palette.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                palette.accentBlue,
                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
            )
        }
        .buttonStyle(.obsidianPressable)
    }
}
