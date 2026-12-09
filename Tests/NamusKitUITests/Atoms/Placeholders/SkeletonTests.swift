import Foundation
import Testing
@testable import NamusKitUI

struct SkeletonBlockTests {
    @Test("A block without a height is one line tall; without a width it stretches")
    func sizes() {
        let line = SkeletonBlockMetrics.size(.roundedRectangle, width: nil, height: nil, lineHeight: 17)
        #expect(line.width == nil)
        #expect(line.height == 17)
        let sized = SkeletonBlockMetrics.size(.capsule, width: 80, height: 24, lineHeight: 17)
        #expect(sized.width == 80)
        #expect(sized.height == 24)
        let wide = SkeletonBlockMetrics.size(.rectangle, width: 120, height: nil, lineHeight: 17)
        #expect(wide.width == 120)
        #expect(wide.height == 17)
    }

    @Test("A circle takes its missing side from the other, or one line when it has neither")
    func circles() {
        let byWidth = SkeletonBlockMetrics.size(.circle, width: 40, height: nil, lineHeight: 17)
        #expect(byWidth.width == 40 && byWidth.height == 40)
        let byHeight = SkeletonBlockMetrics.size(.circle, width: nil, height: 32, lineHeight: 17)
        #expect(byHeight.width == 32 && byHeight.height == 32)
        let byLine = SkeletonBlockMetrics.size(.circle, width: nil, height: nil, lineHeight: 17)
        #expect(byLine.width == 17 && byLine.height == 17)
    }

    @Test("A rounded block takes the theme's small corners", arguments: ThemeFamily.allCases)
    func corners(family: ThemeFamily) {
        let corners = family.theme.corners
        let rounded = SkeletonBlockMetrics.shape(.roundedRectangle, corners: corners)
        #expect(rounded == .roundedRectangle(radius: corners.small))
        #expect(SkeletonBlockMetrics.shape(.rectangle, corners: corners) == .rectangle)
        #expect(SkeletonBlockMetrics.shape(.capsule, corners: corners) == .capsule)
        #expect(SkeletonBlockMetrics.shape(.circle, corners: corners) == .circle)
    }
}

struct SkeletonPulseTests {
    @Test("Reduced motion doesn't pulse; livelier motion pulses quicker")
    func periods() throws {
        #expect(SkeletonPulse.period(for: .reduced) == nil)
        let calm = try #require(SkeletonPulse.period(for: .calm))
        let standard = try #require(SkeletonPulse.period(for: .standard))
        let expressive = try #require(SkeletonPulse.period(for: .expressive))
        #expect(calm > standard && standard > expressive)
    }

    @Test("A pulse starts opaque, fades to its lowest halfway and comes back, the same in every pulse")
    func opacity() {
        let period: TimeInterval = 1.6
        let start = Date(timeIntervalSinceReferenceDate: 16)
        #expect(abs(SkeletonPulse.opacity(at: start, period: period) - 1) < 1e-9)
        let halfway = start.addingTimeInterval(period / 2)
        #expect(abs(SkeletonPulse.opacity(at: halfway, period: period) - SkeletonPulse.minimumOpacity) < 1e-9)
        let quarter = SkeletonPulse.opacity(at: start.addingTimeInterval(period / 4), period: period)
        #expect(quarter > SkeletonPulse.minimumOpacity && quarter < 1)
        let nextPulse = SkeletonPulse.opacity(at: start.addingTimeInterval(period * 5 + period / 4), period: period)
        #expect(abs(nextPulse - quarter) < 1e-9)
    }

    @Test("Opacity stays between the lowest and fully opaque, at any time, even before the reference date")
    func bounds() {
        for seconds in stride(from: -10.0, through: 10.0, by: 0.37) {
            let opacity = SkeletonPulse.opacity(at: Date(timeIntervalSinceReferenceDate: seconds), period: 1.2)
            #expect(opacity >= SkeletonPulse.minimumOpacity - 1e-9 && opacity <= 1 + 1e-9, "\(seconds)")
        }
    }

    @Test("A period of zero or less doesn't pulse")
    func emptyPeriod() {
        #expect(SkeletonPulse.opacity(at: Date(timeIntervalSinceReferenceDate: 3), period: 0) == 1)
        #expect(SkeletonPulse.opacity(at: Date(timeIntervalSinceReferenceDate: 3), period: -1) == 1)
    }
}
