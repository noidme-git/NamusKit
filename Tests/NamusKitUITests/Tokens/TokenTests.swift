import CoreGraphics
import Testing
@testable import NamusKitUI

struct SpacingTests {
    @Test("The scale runs from 2 to 48 points")
    func values() {
        #expect(Spacing.scale == [2, 4, 8, 12, 16, 24, 32, 48])
        #expect(Spacing.xxSmall == 2)
        #expect(Spacing.medium == 12)
        #expect(Spacing.xxxLarge == 48)
    }

    @Test("Each step is larger than the last")
    func increasing() {
        for (smaller, larger) in zip(Spacing.scale, Spacing.scale.dropFirst()) {
            #expect(smaller < larger)
        }
    }

    @Test("Every step from 4 up is on the 4-point grid")
    func onTheGrid() {
        for value in Spacing.scale.dropFirst() {
            #expect(value.truncatingRemainder(dividingBy: 4) == 0, "\(value)")
        }
    }
}

struct CornerRadiusTests {
    @Test("The radii run from small controls to floating panels")
    func values() {
        #expect(CornerRadius.scale == [8, 12, 20, 28])
    }

    @Test("A shape inset inside another takes the outer radius less the inset")
    func concentric() {
        #expect(CornerRadius.concentric(outer: 20, inset: 8) == 12)
        #expect(CornerRadius.concentric(outer: 28, inset: 4) == 24)
    }

    @Test("An inset as large as the radius, or larger, leaves square corners")
    func concentricNeverNegative() {
        #expect(CornerRadius.concentric(outer: 12, inset: 12) == 0)
        #expect(CornerRadius.concentric(outer: 6, inset: 8) == 0)
    }
}

struct HitAreaTests {
    @Test("The minimum is Apple's default for the platform")
    func minimum() {
        #if os(macOS)
        #expect(HitArea.minimumSize == 28)
        #else
        #expect(HitArea.minimumSize == 44)
        #endif
    }

    @Test("A small view's area grows about its centre", arguments: [
        (CGRect(x: 10, y: 10, width: 20, height: 20), CGRect(x: -2, y: -2, width: 44, height: 44)),
        (CGRect(x: 0, y: 0, width: 100, height: 30), CGRect(x: 0, y: -7, width: 100, height: 44)),
        (CGRect(x: 0, y: 0, width: 30, height: 100), CGRect(x: -7, y: 0, width: 44, height: 100))
    ] as [(CGRect, CGRect)])
    func grows(rect: CGRect, area: CGRect) {
        #expect(HitArea.area(around: rect, minimum: 44) == area)
    }

    @Test("A view already large enough keeps its own area")
    func keepsLargeViews() {
        let rect = CGRect(x: 5, y: 5, width: 60, height: 50)
        #expect(HitArea.area(around: rect, minimum: 44) == rect)
    }

    @Test("The hit area's shape is that area")
    func shape() {
        let path = MinimumHitAreaShape(minimum: 44).path(in: CGRect(x: 0, y: 0, width: 24, height: 24))
        #expect(path.boundingRect == CGRect(x: -10, y: -10, width: 44, height: 44))
    }
}

struct MotionTests {
    @Test("With Reduce Motion, every motion is the short fade", arguments: Motion.allCases)
    func reduced(motion: Motion) {
        #expect(motion.animation(reduceMotion: true) == Motion.reduced)
        #expect(motion.animation(reduceMotion: false) == motion.animation)
    }

    @Test("Each motion has its own spring")
    func distinct() {
        #expect(Motion.standard.animation != Motion.quick.animation)
        #expect(Motion.standard.animation != Motion.emphasized.animation)
        #expect(Motion.quick.animation != Motion.emphasized.animation)
    }
}
