import Foundation
import NamusKitUITesting
import Testing
@testable import NamusKitUI

struct SkeletonBlockTests {
    @Test("A block without a height is as tall as body text's type; without a width it stretches")
    func sizes() {
        let line = SkeletonBlockMetrics.size(.roundedRectangle, width: nil, height: nil, textHeight: 17)
        #expect(line.width == nil)
        #expect(line.height == 17)
        let sized = SkeletonBlockMetrics.size(.capsule, width: 80, height: 24, textHeight: 17)
        #expect(sized.width == 80)
        #expect(sized.height == 24)
        let wide = SkeletonBlockMetrics.size(.rectangle, width: 120, height: nil, textHeight: 17)
        #expect(wide.width == 120)
        #expect(wide.height == 17)
    }

    @Test("A circle takes its missing side from the other, or the text's height when it has neither")
    func circles() {
        let byWidth = SkeletonBlockMetrics.size(.circle, width: 40, height: nil, textHeight: 17)
        #expect(byWidth.width == 40 && byWidth.height == 40)
        let byHeight = SkeletonBlockMetrics.size(.circle, width: nil, height: 32, textHeight: 17)
        #expect(byHeight.width == 32 && byHeight.height == 32)
        let byLine = SkeletonBlockMetrics.size(.circle, width: nil, height: nil, textHeight: 17)
        #expect(byLine.width == 17 && byLine.height == 17)
    }

    @Test("A block that stands for text is body text's type size, and grows with Dynamic Type")
    func textHeight() {
        #expect(SkeletonBlockMetrics.textHeight(textScale: 1) == Typography.pointSize(of: .body))
        #expect(SkeletonBlockMetrics.textHeight(textScale: 2) == 2 * Typography.pointSize(of: .body))
    }

    @Test("A rounded block takes the theme's small corners", arguments: Theme.Family.allCases)
    func corners(family: Theme.Family) {
        let corners = family.theme.corners
        let rounded = SkeletonBlockMetrics.shape(.roundedRectangle, corners: corners)
        #expect(rounded == .roundedRectangle(radius: corners.small))
        #expect(SkeletonBlockMetrics.shape(.rectangle, corners: corners) == .rectangle)
        #expect(SkeletonBlockMetrics.shape(.capsule, corners: corners) == .capsule)
        #expect(SkeletonBlockMetrics.shape(.circle, corners: corners) == .circle)
    }
}

struct SkeletonAccessibilityTests {
    @Test("While loading, VoiceOver skips the placeholder's parts and hears one Loading element in their place")
    @MainActor
    func loading() throws {
        let accessibility = SkeletonAccessibility(isLoading: true)
        #expect(accessibility.content.isHidden)
        let loading = try #require(accessibility.loading)
        #expect(loading.element == .ignoringParts)
        #expect(loading.englishLabel == "Loading")
        #expect(!loading.isHidden)
    }

    @Test("Once loaded, VoiceOver reads the content itself, and no Loading element")
    func loaded() {
        let accessibility = SkeletonAccessibility(isLoading: false)
        #expect(accessibility.content == ViewAccessibility())
        #expect(accessibility.loading == nil)
    }

    @Test("A block of its own stands for nothing yet, so VoiceOver skips it")
    func block() {
        #expect(SkeletonAccessibility.block.isHidden)
    }
}
