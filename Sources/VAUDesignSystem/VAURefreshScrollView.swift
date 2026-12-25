import SwiftUI
import VAUCore

/// The scroll view owns the drag. Its first row anchors the artwork above the content.
public struct VAURefreshScrollView<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull = FlightRefreshState()
    private let language: AppLanguage
    private let onRefresh: @MainActor () async -> Void
    private let content: Content

    public init(
        language: AppLanguage,
        onRefresh: @escaping @MainActor () async -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.language = language
        self.onRefresh = onRefresh
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: pull.inset)
                    .overlay(alignment: .bottom) {
                        if pull.isVisible {
                            FlightRefreshIndicator(pull: pull, reduceMotion: reduceMotion)
                                .frame(height: pull.height)
                                .clipped()
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(L10n.string(
                                    pull.startedAt == nil ? "common.refresh" : "common.loading", language: language
                                ))
                        }
                    }
                    .allowsHitTesting(false)
                content
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            Self.distance(in: geometry)
        } action: { _, distance in
            pull.move(to: distance)
        }
        .onScrollPhaseChange { old, phase, context in
            if phase == .interacting {
                pull.beginDrag()
            } else if old == .interacting {
                pull.endDrag(at: Self.distance(in: context.geometry),
                             released: phase == .decelerating || phase == .idle)
            }
        }
        .vauSensoryFeedback(trigger: pull.armed, style: .lightImpact) { !$0 && $1 }
        .vauSensoryFeedback(trigger: pull.completedCircuit, style: .selection) { !$0 && $1 }
        .accessibilityAction(named: Text(L10n.string("common.refresh", language: language))) {
            pull.start()
        }
        .task(id: pull.startedAt) {
            guard let start = pull.startedAt else { return }
            await onRefresh()
            guard !Task.isCancelled, start == pull.startedAt else { return }
            if !reduceMotion {
                // Only the artwork waits for lift-off. Data is published immediately.
                let delay = pull.launchDuration - Date.now.timeIntervalSince(start)
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard !Task.isCancelled else { return }
                pull.departedAt = .now
                try? await Task.sleep(for: .seconds(VAUAnimation.snappyDuration))
            }
            guard !Task.isCancelled else { return }
            withAnimation(VAUAnimation.reduced(.snappy, reduceMotion: reduceMotion)) {
                pull.finish()
            }
        }
        .onDisappear { pull = FlightRefreshState() }
    }

    private nonisolated static func distance(in geometry: ScrollGeometry) -> CGFloat {
        max(0, -geometry.contentOffset.y - geometry.contentInsets.top)
    }
}

struct FlightRefreshState {
    // Distances are visible rubber-band displacement, measured from the resting inset.
    static let revealDistance: CGFloat = 56
    static let threshold = revealDistance + VAUSpacing.xxl
    static let circuitDistance = threshold + 5 * VAUSpacing.xxl
    private(set) var distance: CGFloat = 0
    private var dragging = false
    private(set) var armed = false
    private(set) var circuitBeganAt: Date?
    private(set) var depth: CGFloat = 0
    private(set) var completedCircuit = false
    private(set) var startedAt: Date?
    var departedAt: Date?

    // Once the aircraft has banked around the right edge, carry it forward
    // through the turn on release. Shorter pulls lead straight into cruise.
    var followsCircuit: Bool { depth >= 0.16 }
    var launchDuration: TimeInterval {
        followsCircuit ? VAUAnimation.smoothDuration + VAUAnimation.pressDuration : VAUAnimation.smoothDuration
    }

    // As the rubber band springs back, replace just the lost space with padding.
    var inset: CGFloat {
        guard startedAt != nil else { return 0 }
        let extra = min(1, depth / 0.16) * (VAUSpacing.xxl + VAUSpacing.xs)
        return max(0, VAUSpacing.xxl * 2 + extra - distance)
    }
    var height: CGFloat { distance + inset }
    var isVisible: Bool { startedAt != nil || (dragging && distance > Self.revealDistance) }
    var progress: CGFloat {
        guard startedAt == nil else { return 1 }
        return min(1, max(0, (distance - Self.revealDistance) / (Self.threshold - Self.revealDistance)))
    }

    mutating func beginDrag() {
        dragging = startedAt == nil
    }

    mutating func move(to distance: CGFloat) {
        self.distance = max(0, distance)
        guard dragging else { return }
        // A small dead band prevents repeated haptics from fingertip jitter.
        armed = distance >= Self.threshold - (armed ? VAUSpacing.xs : 0)
        depth = max(0, (distance - Self.threshold) / (Self.circuitDistance - Self.threshold))
        if depth == 0 {
            circuitBeganAt = nil
        } else if circuitBeganAt == nil {
            circuitBeganAt = .now
        }
        completedCircuit = distance >= Self.circuitDistance - (completedCircuit ? VAUSpacing.sm : 0)
    }

    mutating func endDrag(at distance: CGFloat, released: Bool) {
        move(to: distance)
        let shouldRefresh = dragging && armed && released
        dragging = false
        armed = false
        if shouldRefresh {
            start()
        } else if startedAt == nil {
            resetCircuit()
        }
    }

    mutating func start() {
        guard startedAt == nil else { return }
        dragging = false
        armed = false
        startedAt = .now
    }

    mutating func finish() {
        startedAt = nil
        departedAt = nil
        resetCircuit()
    }

    private mutating func resetCircuit() {
        depth = 0
        completedCircuit = false
        circuitBeganAt = nil
    }
}
