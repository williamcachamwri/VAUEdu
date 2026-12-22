import SwiftUI

nonisolated public enum VAUAnimation {
    public static let snappyDuration: Double = 0.28
    public static let smoothDuration: Double = 0.42
    public static let cardFlipDuration: Double = 0.48
    public static let cardFlipBounce: Double = 0.14
    public static let pressDuration: Double = 0.14
    public static let reducedCrossfadeDuration: Double = 0.18

    public static let pressScale: CGFloat = 0.97
    public static let entranceHiddenScale: CGFloat = 0.95
    public static let entranceOffsetY: CGFloat = 8

    public static let staggerStepSeconds: Double = 0.035
    public static let maxStaggerIndex: Int = 6
    public static let maxStaggerSeconds: Double = Double(maxStaggerIndex) * staggerStepSeconds

    public static let snappy: Animation = .spring(duration: snappyDuration, bounce: 0.0)
    public static let smooth: Animation = .spring(duration: smoothDuration, bounce: 0.0)
    public static let cardFlip: Animation = .spring(duration: cardFlipDuration, bounce: cardFlipBounce)
    public static let press: Animation = .spring(duration: pressDuration, bounce: 0.0)
    public static let reducedCrossfade: Animation = .easeOut(duration: reducedCrossfadeDuration)

    public static func reduced(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reducedCrossfade : animation
    }

    public static func staggerDelay(index: Int, reduceMotion: Bool = false) -> Double {
        guard !reduceMotion, index > 0 else { return 0 }
        let clamped = min(index, maxStaggerIndex)
        return Double(clamped) * staggerStepSeconds
    }

    public static func entranceScale(visible: Bool, reduceMotion: Bool) -> CGFloat {
        if visible || reduceMotion {
            return 1.0
        }
        return entranceHiddenScale
    }

    public static func entranceOffset(visible: Bool, reduceMotion: Bool) -> CGFloat {
        if visible || reduceMotion {
            return 0
        }
        return entranceOffsetY
    }

    public static func entranceOpacity(visible: Bool) -> Double {
        visible ? 1.0 : 0.0
    }
}

public struct VAUEntranceModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let visible: Bool
    private let index: Int

    public init(visible: Bool, index: Int = 0) {
        self.visible = visible
        self.index = index
    }

    public func body(content: Content) -> some View {
        let baseAnimation = VAUAnimation.reduced(
            VAUAnimation.snappy,
            reduceMotion: reduceMotion
        )
        let delay = VAUAnimation.staggerDelay(index: index, reduceMotion: reduceMotion)

        content
            .opacity(VAUAnimation.entranceOpacity(visible: visible))
            .scaleEffect(VAUAnimation.entranceScale(visible: visible, reduceMotion: reduceMotion))
            .offset(y: VAUAnimation.entranceOffset(visible: visible, reduceMotion: reduceMotion))
            .animation(baseAnimation.delay(delay), value: visible)
    }
}

extension View {
    public func vauEntrance(visible: Bool, index: Int = 0) -> some View {
        modifier(VAUEntranceModifier(visible: visible, index: index))
    }
}
