import SwiftUI
import VAUCore

/// A vertical scroll view whose overscroll doubles as the runway. The scroll view
/// owns the gesture, including cancellation and arbitration with horizontal pages.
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
            content
                .overlay(alignment: .top) {
                    if pull.height > 0 {
                        FlightRefreshIndicator(pull: pull, reduceMotion: reduceMotion)
                            .frame(height: pull.height)
                            .clipped()
                            .alignmentGuide(.top) { $0[.bottom] }
                            .allowsHitTesting(false)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(L10n.string(
                                pull.startedAt == nil ? "common.refresh" : "common.loading", language: language
                            ))
                    }
                }
                .padding(.top, pull.inset)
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
        .accessibilityAction(named: Text(L10n.string("common.refresh", language: language))) {
            pull.start()
        }
        .task(id: pull.startedAt) {
            guard let start = pull.startedAt else { return }
            await onRefresh()
            guard !Task.isCancelled, start == pull.startedAt else { return }
            if !reduceMotion {
                // Only the artwork waits for lift-off. Data is published immediately.
                let delay = VAUAnimation.smoothDuration - Date.now.timeIntervalSince(start)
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
    static let threshold = VAUSpacing.xxl * 2 + VAUSpacing.sm
    private(set) var distance: CGFloat = 0
    private var dragging = false
    private(set) var armed = false
    private(set) var startedAt: Date?
    var departedAt: Date?

    // As the rubber band springs back, replace just the lost space with padding.
    var inset: CGFloat { startedAt == nil ? 0 : max(0, VAUSpacing.xxl * 2 - distance) }
    var height: CGFloat { distance + inset }
    var progress: CGFloat { startedAt == nil ? min(1, distance / Self.threshold) : 1 }

    mutating func beginDrag() {
        dragging = startedAt == nil
    }

    mutating func move(to distance: CGFloat) {
        self.distance = max(0, distance)
        guard dragging else { return }
        // A small dead band prevents repeated haptics from fingertip jitter.
        armed = distance >= Self.threshold - (armed ? VAUSpacing.xs : 0)
    }

    mutating func endDrag(at distance: CGFloat, released: Bool) {
        move(to: distance)
        let shouldRefresh = dragging && armed && released
        dragging = false
        armed = false
        if shouldRefresh { start() }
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
    }
}
