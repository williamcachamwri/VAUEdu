import SwiftUI
import VAUCore
#if os(iOS)
import UIKit
#endif

nonisolated enum StubPull {
    static let width: CGFloat = 88
    static let notch: CGFloat = 8

    /// Resolve the axis once. Bias ambiguous diagonals toward scrolling.
    static func startsTear(_ delta: CGSize) -> Bool {
        delta.width.isFinite && delta.height.isFinite && -delta.width > 1.3 * abs(delta.height)
    }

    static func progress(x: CGFloat) -> CGFloat {
        x.isFinite ? min(1, max(0, -x / width)) : 0
    }
}

#if os(iOS)
struct StubPan: UIGestureRecognizerRepresentable {
    var bidirectional = false
    var progress: (CGFloat) -> CGFloat = { StubPull.progress(x: $0) }
    let update: (CGFloat) -> Void
    let finish: (CGFloat, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var bidirectional = false

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let delta = pan.translation(in: nil)
            let direction = delta == .zero ? pan.velocity(in: nil) : delta
            let x = bidirectional ? -abs(direction.x) : direction.x
            return StubPull.startsTear(.init(width: x, height: direction.y))
        }

        // Only the enclosing scroll pan waits for this stub to reject a vertical drag.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer
            else { return false }
            return gestureRecognizer.view?.isDescendant(of: scroll) == true
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        let coordinator = Coordinator()
        coordinator.bidirectional = bidirectional
        return coordinator
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = pan.translation(in: nil).x
        switch pan.state {
        case .began, .changed: update(progress(x))
        case .ended:
            let projected = x + pan.velocity(in: nil).x * 0.14
            finish(progress(x), progress(projected))
        case .cancelled, .failed: finish(0, 0)
        default: break
        }
    }
}
#endif

public struct StudentIDCardPreview: View {
    private let profile: StudentSummaryProfile
    private let avatarData: Data?
    private let language: AppLanguage
    private let isPresented: Bool
    private let onOpenQR: () -> Void
    private let onTap: () -> Void

    public init(
        profile: StudentSummaryProfile,
        avatarData: Data? = nil,
        language: AppLanguage,
        isPresented: Bool = false,
        onOpenQR: (() -> Void)? = nil,
        onTap: @escaping () -> Void
    ) {
        self.profile = profile
        self.avatarData = avatarData
        self.language = language
        self.isPresented = isPresented
        self.onTap = onTap
        self.onOpenQR = onOpenQR ?? onTap
    }

    public var body: some View {
        QRStubPass(language: language, isPresented: isPresented, onOpenQR: onOpenQR) { progress in
            CompactBoardingPass(profile: profile, avatarData: avatarData, language: language,
                                progress: progress, onTap: onTap)
        }
    }
}

/// Both the home pass and the personal pass use the same stationary gesture target.
struct QRStubPass<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @State private var pull: CGFloat = 0
    #else
    @GestureState(resetTransaction: Transaction(animation: .smooth(duration: 0.24))) private var pull: CGFloat = 0
    #endif
    @State private var released = false
    let language: AppLanguage
    let isPresented: Bool
    let onOpenQR: () -> Void
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        content(reduceMotion ? 0 : (released ? 1.4 : pull))
        .overlay(alignment: .trailing) {
            // Keep the hit area still while the paper moves beneath the finger.
            Group {
                #if os(iOS)
                StudentTearSurface(zone: .qr, update: { pull = $0 }, finish: finishPull, tap: openQR)
                #else
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: openQR)
                    .simultaneousGesture(drag)
                #endif
            }
                .frame(width: StubPull.width)
                .frame(maxHeight: .infinity)
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(L10n.string("home.student_card_qr", language: language))
                .accessibilityAction { openQR() }
        }
        .allowsHitTesting(!released && !isPresented)
        .sensoryFeedback(.impact(weight: .light), trigger: Int(pull * 5)) { old, new in
            new > old && !reduceMotion
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: released) { !$0 && $1 }
    }

    #if os(iOS)
    private func finishPull(_ actual: CGFloat, _ predicted: CGFloat) {
        if TicketPull.releases(actual, predicted: predicted) {
            openQR()
            pull = 0
        } else {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) { pull = 0 }
        }
    }
    #else
    private var drag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($pull) { value, state, _ in
                state = StubPull.startsTear(value.translation) ? StubPull.progress(x: value.translation.width) : 0
            }
            .onEnded { value in
                guard StubPull.startsTear(value.translation) else { return }
                let actual = StubPull.progress(x: value.translation.width)
                let predicted = StubPull.progress(x: value.predictedEndTranslation.width)
                if TicketPull.releases(actual, predicted: predicted) { openQR() }
            }
    }

    #endif

    private func openQR() {
        guard !released, !isPresented else { return }
        guard !reduceMotion else { onOpenQR(); return }
        withAnimation(.easeIn(duration: pull > 0 ? 0.18 : 0.34)) {
            released = true
        } completion: {
            onOpenQR()
            released = false
        }
    }
}

/// Both pieces follow the same fibers. Only the paper above the hinge has split.
nonisolated struct StubEdge: Shape {
    let stub: Bool
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        let x = stub ? r.minX : r.maxX
        let outside = stub ? r.maxX : r.minX
        let radius = StubPull.notch
        let dx = (stub ? 1 : -1) * radius
        var p = Path()
        p.move(to: CGPoint(x: outside, y: 0))
        p.addLine(to: CGPoint(x: x + dx, y: 0))
        p.addCurve(to: CGPoint(x: x, y: radius),
                   control1: CGPoint(x: x + dx, y: radius * 0.552),
                   control2: CGPoint(x: x + dx * 0.552, y: radius))
        let tip = min(r.height - radius, r.height * progress)
        if tip > radius {
            for y in stride(from: Int(radius) + 1, to: Int(tip), by: 2) {
                let fiber = CGFloat((y * 17 + y * y) % 13) / 9
                p.addLine(to: CGPoint(x: x + (stub ? fiber : -fiber), y: CGFloat(y)))
            }
            p.addLine(to: CGPoint(x: x, y: tip))
        }
        p.addLine(to: CGPoint(x: x, y: r.maxY - radius))
        p.addCurve(to: CGPoint(x: x + dx, y: r.maxY),
                   control1: CGPoint(x: x + dx * 0.552, y: r.maxY - radius),
                   control2: CGPoint(x: x + dx, y: r.maxY - radius * 0.552))
        p.addLine(to: CGPoint(x: outside, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Hinge the free portion around the diagonal joining the tear tip to the outer edge.
/// The lower portion stays registered with the pass until the very last perforation.
struct PaperFold: ViewModifier, Animatable {
    var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let amount = min(1, max(0, progress))
        let flight = min(1, max(0, (progress - 1) / 0.4))
        let slope = 0.42
        let paper = content
            .clipShape(StubEdge(stub: true, progress: amount))
            .clipShape(.rect(bottomTrailingRadius: 19, topTrailingRadius: 19))
        paper.opacity(0)
            .overlay {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    let y = amount * h
                    let corner = y + w * slope
                    let bottom = Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: corner))
                        p.addLine(to: CGPoint(x: w, y: h + w))
                        p.addLine(to: CGPoint(x: 0, y: h + w))
                        p.closeSubpath()
                    }
                    let top = Path { p in
                        p.move(to: .zero)
                        p.addLine(to: CGPoint(x: w, y: 0))
                        p.addLine(to: CGPoint(x: w, y: corner))
                        p.addLine(to: CGPoint(x: 0, y: y))
                        p.closeSubpath()
                    }
                    if amount == 0 {
                        paper
                    } else {
                        paper.clipShape(bottom)
                        paper
                            .overlay {
                                LinearGradient(colors: [.clear, .white.opacity(0.26 * amount), .black.opacity(0.20 * amount)],
                                               startPoint: .topTrailing, endPoint: .bottomLeading)
                                    .clipShape(StubEdge(stub: true, progress: amount))
                                    .clipShape(.rect(bottomTrailingRadius: 19, topTrailingRadius: 19))
                            }
                            .clipShape(top)
                            .shadow(color: .black.opacity(0.3 * amount), radius: 6 * amount, x: -4 * amount, y: 3 * amount)
                            .rotation3DEffect(.degrees(-62 * amount + 44 * flight), axis: (1, slope, 0),
                                              anchor: UnitPoint(x: 0, y: amount), perspective: 0.18)
                            .rotationEffect(.degrees(-14 * flight))
                            .offset(x: -w * flight, y: -24 * flight)
                            .opacity(1 - flight * flight)
                    }
                    Canvas { context, size in
                        let count = max(1, Int((size.height - 20) / 7))
                        let step = (size.height - 20) / CGFloat(count)
                        for i in 0..<count {
                            let center = 10 + (CGFloat(i) + 0.5) * step
                            guard center > y else { continue }
                            let ink = center < 40 ? Color.white : PassPrint.muted
                            context.fill(Path(roundedRect: CGRect(x: 0.5, y: center - 2, width: 1, height: 4),
                                              cornerRadius: 0.5), with: .color(ink.opacity(0.5)))
                        }
                    }
                    .offset(x: -1)
                }
            }
    }
}
