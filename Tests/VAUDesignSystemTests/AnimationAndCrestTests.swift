import Foundation
import SwiftUI
import Testing
import VAUCore
import VAUDesignSystem

@Suite("Animation, Motion, and Crest Geometry")
struct AnimationAndCrestTests {
    @Test func reducedMotionReturnsCrossfadeFallback() {
        #expect(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: true) == VAUAnimation.reducedCrossfade)
        #expect(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: true) == VAUAnimation.reducedCrossfade)
        #expect(VAUAnimation.reduced(VAUAnimation.cardFlip, reduceMotion: true) == VAUAnimation.reducedCrossfade)
        #expect(VAUAnimation.reduced(VAUAnimation.press, reduceMotion: true) == VAUAnimation.reducedCrossfade)

        #expect(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: false) == VAUAnimation.snappy)
        #expect(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: false) == VAUAnimation.smooth)
        #expect(VAUAnimation.reduced(VAUAnimation.cardFlip, reduceMotion: false) == VAUAnimation.cardFlip)
        #expect(VAUAnimation.reduced(VAUAnimation.press, reduceMotion: false) == VAUAnimation.press)
    }

    @Test func entranceNeverStartsFromZeroScaleAndHonorsReduceMotion() {
        #expect(VAUAnimation.pressScale == 0.97)
        #expect(VAUAnimation.entranceHiddenScale == 0.95)
        #expect(VAUAnimation.entranceHiddenScale > 0.9)

        #expect(VAUAnimation.entranceScale(visible: false, reduceMotion: false) == 0.95)
        #expect(VAUAnimation.entranceScale(visible: true, reduceMotion: false) == 1.0)
        #expect(VAUAnimation.entranceScale(visible: false, reduceMotion: true) == 1.0)

        #expect(VAUAnimation.entranceOffset(visible: false, reduceMotion: false) > 0)
        #expect(VAUAnimation.entranceOffset(visible: true, reduceMotion: false) == 0)
        #expect(VAUAnimation.entranceOffset(visible: false, reduceMotion: true) == 0)

        #expect(VAUAnimation.entranceOpacity(visible: false) == 0.0)
        #expect(VAUAnimation.entranceOpacity(visible: true) == 1.0)
    }

    @Test func staggerDelayUses35msStepsWithHardCapAndReduceMotionZero() {
        #expect(VAUAnimation.staggerDelay(index: -2) == 0)
        #expect(VAUAnimation.staggerDelay(index: 0) == 0)
        #expect(abs(VAUAnimation.staggerDelay(index: 1) - 0.035) < 0.0001)
        #expect(abs(VAUAnimation.staggerDelay(index: 3) - 0.105) < 0.0001)
        #expect(abs(VAUAnimation.staggerDelay(index: 6) - 0.210) < 0.0001)

        // Indices beyond the cap must never delay past maxStaggerSeconds.
        #expect(abs(VAUAnimation.staggerDelay(index: 7) - VAUAnimation.maxStaggerSeconds) < 0.0001)
        #expect(abs(VAUAnimation.staggerDelay(index: 42) - VAUAnimation.maxStaggerSeconds) < 0.0001)

        // Reduce motion eliminates all stagger latency.
        #expect(VAUAnimation.staggerDelay(index: 4, reduceMotion: true) == 0)
        #expect(VAUAnimation.staggerDelay(index: 20, reduceMotion: true) == 0)
    }

    @Test func skeletonOpacityFreezesUnderReduceMotion() {
        let dimmed = VAUSkeletonBlock.opacity(isDimmed: true, reduceMotion: false)
        let bright = VAUSkeletonBlock.opacity(isDimmed: false, reduceMotion: false)
        #expect(dimmed < bright)
        #expect(dimmed == VAUSkeletonBlock.pulseRange.lowerBound)
        #expect(bright == VAUSkeletonBlock.pulseRange.upperBound)

        #expect(VAUSkeletonBlock.opacity(isDimmed: true, reduceMotion: true) == VAUSkeletonBlock.restingOpacity)
        #expect(VAUSkeletonBlock.opacity(isDimmed: false, reduceMotion: true) == VAUSkeletonBlock.restingOpacity)
    }

    @Test(arguments: [18.0, 24.0, 48.0, 120.0])
    func crestMarkProducesCenteredNonEmptyBoundsAcrossIconSizes(size: CGFloat) {
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        let path = VAUCrestMark().path(in: rect)
        let bounds = path.boundingRect

        #expect(!path.isEmpty)
        #expect(bounds.width > size * 0.7)
        #expect(bounds.height > size * 0.65)
        #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(bounds))
        #expect(abs(bounds.midX - rect.midX) < 0.01)
    }

    @Test func crestMarkHandlesNonSquareAndEmptyRectsGracefully() {
        let wideRect = CGRect(x: 10, y: 20, width: 120, height: 60)
        let wideBounds = VAUCrestMark().path(in: wideRect).boundingRect
        #expect(!wideBounds.isEmpty)
        #expect(wideRect.insetBy(dx: -0.01, dy: -0.01).contains(wideBounds))
        #expect(abs(wideBounds.midX - wideRect.midX) < 0.01)

        #expect(VAUCrestMark().path(in: .zero).isEmpty)
        #expect(VAUCrestMark().path(in: CGRect(x: 0, y: 0, width: 0, height: 40)).isEmpty)
    }

    @Test func hapticStylesMapToSensoryFeedbackAndBannerFormatsRelativeTime() {
        let styles: [HapticFeedbackStyle] = [
            .selection, .lightImpact, .mediumImpact, .success, .warning, .error,
        ]
        #expect(styles.map(\.sensoryFeedback).count == 6)

        let now = Date(timeIntervalSince1970: 1_766_380_000)
        let fiveMinutesAgo = now.addingTimeInterval(-300)
        let formatted = StaleDataBanner.relativeTimestamp(
            for: fiveMinutesAgo,
            relativeTo: now,
            locale: Locale(identifier: "en_US")
        )
        #expect(!formatted.isEmpty)
    }
}
