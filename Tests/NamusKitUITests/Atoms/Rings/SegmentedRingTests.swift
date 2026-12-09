import SwiftUI
import Testing
@testable import NamusKitUI

struct SegmentedRingTests {
    @Test("No items draw nothing, one a whole ring, and more an arc each from the top, gaps between", arguments: [
        0, 1, 2, 3, 12, 40
    ])
    func spans(count: Int) throws {
        let spans = SegmentedRingLook.spans(count: count)
        #expect(spans.count == count)
        guard count > 0 else { return }
        if count == 1 {
            #expect(spans == [0...1])
            return
        }
        let gap = SegmentedRingLook.gap(count: count)
        let first = try #require(spans.first)
        #expect(abs(first.lowerBound - gap / 2) < 1e-12)
        for (index, span) in spans.enumerated() {
            let share = 1 / Double(count)
            #expect(abs(span.upperBound - span.lowerBound - (share - gap)) < 1e-12, "\(index)")
            #expect(span.upperBound - span.lowerBound > gap, "an arc is longer than the gap beside it")
        }
        for (earlier, later) in zip(spans, spans.dropFirst()) {
            #expect(abs(later.lowerBound - earlier.upperBound - gap) < 1e-12)
        }
    }

    @Test("Gaps narrow as the items grow many, never widening, and none separate a single item")
    func gapsNarrow() {
        let gaps = (1...60).map(SegmentedRingLook.gap)
        #expect(gaps[0] == 0)
        #expect(SegmentedRingLook.gap(count: 2) == SegmentedRingLook.maximumGap)
        for (fewer, more) in zip(gaps.dropFirst(), gaps.dropFirst(2)) {
            #expect(more <= fewer)
        }
        #expect(SegmentedRingLook.gap(count: 40) < SegmentedRingLook.gap(count: 10))
    }

    @Test("New items are in the accent, seen ones in the secondary colour, and both stand out on every surface")
    func colours() {
        for testCase in ContrastCases.cases {
            let palette = testCase.palette
            #expect(SegmentedRingLook.color(isSeen: false, in: palette) == palette.accent.text)
            #expect(SegmentedRingLook.color(isSeen: true, in: palette) == palette.secondaryText)
            for isSeen in [false, true] {
                let colour = SegmentedRingLook.color(isSeen: isSeen, in: palette)
                for surface in testCase.surfaces {
                    let ratio = colour.contrastRatio(with: surface)
                    #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), seen: \(isSeen): \(ratio)")
                }
            }
        }
    }

    @Test(
        "Arcs are as thick as the theme's emphasized edge; seen ones a step thinner with Differentiate Without Color",
        arguments: Theme.Family.allCases
    )
    func thickness(family: Theme.Family) {
        let borders = family.theme.borders
        let emphasized = borders.emphasized
        #expect(SegmentedRingLook.thickness(isSeen: false, borders: borders, differentiatesWithoutColor: false)
            == emphasized)
        #expect(SegmentedRingLook.thickness(isSeen: true, borders: borders, differentiatesWithoutColor: false)
            == emphasized)
        #expect(SegmentedRingLook.thickness(isSeen: false, borders: borders, differentiatesWithoutColor: true)
            == emphasized)
        let seen = SegmentedRingLook.thickness(isSeen: true, borders: borders, differentiatesWithoutColor: true)
        #expect(seen < emphasized)
        #expect(seen >= .hairline)
    }

    @Test("A thin emphasized edge makes seen arcs a hairline, never none")
    func thinnest() {
        var borders = Theme.Borders.standard
        borders.emphasized = .thin
        #expect(SegmentedRingLook.thickness(isSeen: true, borders: borders, differentiatesWithoutColor: true)
            == .hairline)
    }

    @Test("Differentiate Without Color reaches the ring through the resolved theme")
    func differentiatesThroughTheTheme() {
        let settings = AccessibilityPreferences(differentiatesWithoutColor: true)
        #expect(ResolvedTheme(theme: .glass, settings: settings).settings.differentiatesWithoutColor)
    }

    @Test("VoiceOver skips the ring, and it takes no taps: the element it sits in says what it shows")
    func accessibility() {
        let accessibility = SegmentedRingLook.accessibility
        #expect(accessibility == .hidden)
        #expect(accessibility.actions.isEmpty)
        #expect(!accessibility.isControl)
    }
}
