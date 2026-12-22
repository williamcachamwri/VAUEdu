import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUMapEngine

public struct CampusMapView<Scene3DContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var controller: CampusMapController
    private let language: AppLanguage
    private let initialFocusRoom: String?
    private let onOpenAppleMaps: (CampusGate) -> Void
    private let scene3DContent: (CampusMapController, VAUColorTokens) -> Scene3DContent

    @State private var showsSearchSheet = false
    @State private var roomNotFoundMessage: String?
    @State private var didApplyInitialRoom = false
    @State private var hudHapticTick = 0

    public init(
        controller: CampusMapController = CampusMapController(),
        language: AppLanguage = .vi,
        initialFocusRoom: String? = nil,
        onOpenAppleMaps: @escaping (CampusGate) -> Void = { _ in },
        @ViewBuilder scene3DContent: @escaping (CampusMapController, VAUColorTokens) -> Scene3DContent
    ) {
        self.controller = controller
        self.language = language
        self.initialFocusRoom = initialFocusRoom
        self.onOpenAppleMaps = onOpenAppleMaps
        self.scene3DContent = scene3DContent
    }

    public var body: some View {
        ZStack {
            Group {
                switch controller.renderMode {
                case .threeD:
                    scene3DContent(controller, palette)
                case .twoD:
                    Campus2DVectorCanvas(controller: controller)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(
                VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion),
                value: controller.renderMode
            )

            VStack(spacing: VAUSpacing.xs) {
                topHUDRow

                if let roomNotFoundMessage {
                    notFoundBanner(roomNotFoundMessage)
                        .transition(.opacity)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.top, VAUSpacing.sm)

            HStack {
                Spacer(minLength: 0)
                CampusFloorScrubber(controller: controller, language: language)
            }
            .padding(.trailing, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("map.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: hudHapticTick, style: .selection)
        .task(id: initialFocusRoom) {
            guard !didApplyInitialRoom, let target = initialFocusRoom, !target.isEmpty else { return }
            didApplyInitialRoom = true
            applyRoomFocus(target)
        }
        .sheet(isPresented: $showsSearchSheet) {
            CampusSearchSheet(controller: controller, language: language)
        }
        .sheet(item: selectionSheetBinding) { item in
            CampusDetailSheet(
                controller: controller,
                selection: item.selection,
                language: language,
                onOpenAppleMaps: onOpenAppleMaps,
                onDismiss: {
                    controller.clearSelection()
                }
            )
            .presentationDetents([.fraction(0.34), .medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    private var selectionSheetBinding: Binding<IdentifiableMapSelection?> {
        Binding(
            get: {
                controller.selection.map(IdentifiableMapSelection.init)
            },
            set: { next in
                if next == nil {
                    controller.clearSelection()
                }
            }
        )
    }

    private var topHUDRow: some View {
        VAUFloatingGlassGroup(spacing: VAUSpacing.xs) {
            HStack(spacing: VAUSpacing.xs) {
                campusTogglePill
                renderModePill

                Spacer(minLength: VAUSpacing.xs)

                Button {
                    hudHapticTick += 1
                    showsSearchSheet = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(VAUType.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 40, height: 40)
                        .vauFloatingGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(L10n.string("common.search", language: language))

                Button {
                    onOpenAppleMaps(controller.currentOriginGate)
                } label: {
                    Image(systemName: "map")
                        .font(VAUType.subheadline)
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 40, height: 40)
                        .vauFloatingGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(L10n.string("map.open_apple_maps", language: language))
            }
        }
    }

    private var campusTogglePill: some View {
        HStack(spacing: 2) {
            ForEach(CampusID.allCases) { campus in
                let isSelected = controller.selectedCampus == campus
                Button {
                    guard !isSelected else { return }
                    hudHapticTick += 1
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        controller.selectCampus(campus)
                    }
                } label: {
                    Text(campus == .cs1 ? "CS1" : "CS2")
                        .vauTextStyle(.code)
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color.white : palette.primaryInk)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(isSelected ? palette.accentBlue : Color.clear, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    L10n.string(campus == .cs1 ? "map.campus_cs1" : "map.campus_cs2", language: language)
                )
            }
        }
        .padding(4)
        .vauFloatingGlass(in: Capsule(), interactive: true)
    }

    private var renderModePill: some View {
        HStack(spacing: 2) {
            ForEach(MapRenderMode.allCases) { mode in
                let isSelected = controller.renderMode == mode
                Button {
                    guard !isSelected else { return }
                    hudHapticTick += 1
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        controller.setRenderMode(mode)
                    }
                } label: {
                    Text(L10n.string(mode == .threeD ? "map.mode_3d" : "map.mode_2d", language: language))
                        .vauTextStyle(.code)
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color.white : palette.primaryInk)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(isSelected ? palette.accentCopper : Color.clear, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .vauFloatingGlass(in: Capsule(), interactive: true)
    }

    private func notFoundBanner(_ message: String) -> some View {
        ObsidianCard(
            padding: VAUSpacing.sm,
            cornerRadius: VAURadius.control,
            elevated: true,
            borderColor: palette.warning.opacity(0.35)
        ) {
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "exclamationmark.triangle")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.warning)
                Text(message)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: VAUSpacing.xs)
                Button {
                    roomNotFoundMessage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(VAUType.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func applyRoomFocus(_ rawCode: String) {
        switch controller.focusRoom(rawCode) {
        case .focused:
            roomNotFoundMessage = nil
        case let .notFound(rawInput, _):
            roomNotFoundMessage = L10n.string(
                "map.room_not_found",
                language: language,
                arguments: ["room": rawInput]
            )
        }
    }
}

extension CampusMapView where Scene3DContent == Campus2DVectorCanvas {
    public init(
        controller: CampusMapController = CampusMapController(),
        language: AppLanguage = .vi,
        initialFocusRoom: String? = nil,
        onOpenAppleMaps: @escaping (CampusGate) -> Void = { _ in }
    ) {
        self.init(
            controller: controller,
            language: language,
            initialFocusRoom: initialFocusRoom,
            onOpenAppleMaps: onOpenAppleMaps
        ) { mapController, _ in
            Campus2DVectorCanvas(controller: mapController)
        }
    }
}

private struct IdentifiableMapSelection: Identifiable {
    let selection: MapSelection
    var id: String { selection.id }
}
