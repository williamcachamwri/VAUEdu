import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The QR stub peels inward from the right. The barcode can start at either notch.
nonisolated enum StudentTearZone {
    case qr
    case barcode(width: CGFloat)

    func starts(_ delta: CGSize) -> Bool {
        switch self {
        case .qr: StubPull.startsTear(delta)
        case .barcode(let width):
            width.isFinite && width > 0 && delta.width.isFinite && delta.height.isFinite
                && abs(delta.width) > abs(delta.height)
        }
    }

    func progress(_ delta: CGSize, fromLeft: Bool) -> CGFloat {
        switch self {
        case .qr: StubPull.progress(x: delta.width)
        case .barcode(let width):
            TicketPull.distance(delta, width: width, startsOnLeft: fromLeft)
        }
    }
}

#if os(iOS)
/// A stationary hit target inside the scroll view. The paper can move away
/// from the finger without moving or replacing the recognizer under it.
struct StudentTearSurface: UIViewRepresentable {
    let zone: StudentTearZone
    let update: (CGFloat) -> Void
    let finish: (CGFloat, CGFloat) -> Void
    var tap: (() -> Void)? = nil

    func makeUIView(context: Context) -> HitArea { HitArea(self) }

    func updateUIView(_ view: HitArea, context: Context) {
        view.input = self
    }

    static func dismantleUIView(_ view: HitArea, coordinator: ()) {
        view.removeGestureRecognizer(view.pan)
    }

    final class HitArea: UIView {
        var input: StudentTearSurface
        let pan = UIPanGestureRecognizer()
        private weak var scroll: UIScrollView?
        private var fromLeft = false

        init(_ input: StudentTearSurface) {
            self.input = input
            super.init(frame: .zero)
            isOpaque = false
            backgroundColor = .clear
            pan.maximumNumberOfTouches = 1
            pan.addTarget(self, action: #selector(dragged))
            addGestureRecognizer(pan)
            if input.tap != nil {
                let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
                tap.require(toFail: pan)
                addGestureRecognizer(tap)
            }
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            connectScrollView()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if scroll == nil { connectScrollView() }
        }

        private func connectScrollView() {
            var ancestor = superview
            while let view = ancestor {
                if let parent = view as? UIScrollView {
                    guard scroll !== parent else { return }
                    // Decide priority before recognition. Vertical pans fail
                    // immediately in shouldBegin and keep native refresh/bounce.
                    parent.panGestureRecognizer.require(toFail: pan)
                    scroll = parent
                    return
                }
                ancestor = view.superview
            }
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
            let delta = pan.translation(in: nil)
            let vector = delta == .zero ? pan.velocity(in: nil) : delta
            guard input.zone.starts(CGSize(width: vector.x, height: vector.y)) else { return false }
            fromLeft = vector.x > 0
            return true
        }

        @objc private func tapped() { input.tap?() }

        @objc private func dragged() {
            let delta = pan.translation(in: nil)
            let value = input.zone.progress(CGSize(width: delta.x, height: delta.y), fromLeft: fromLeft)
            switch pan.state {
            case .began, .changed: input.update(value)
            case .ended:
                let speed = pan.velocity(in: nil)
                let predicted = CGSize(width: delta.x + 0.14 * speed.x, height: delta.y + 0.14 * speed.y)
                input.finish(value, input.zone.progress(predicted, fromLeft: fromLeft))
            case .cancelled, .failed: input.finish(0, 0)
            default: break
            }
        }
    }
}
#endif
