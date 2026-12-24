import NamusKitUITesting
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

    /// The ring picked thick and hairline itself, past the theme's edges.
    @Test(
        "Arcs are the theme's emphasized edge; with Differentiate Without Color, the theme's widths for a marked state",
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
            == borders.stateWidth(isMarked: true))
        #expect(SegmentedRingLook.thickness(isSeen: true, borders: borders, differentiatesWithoutColor: true)
            == borders.stateWidth(isMarked: false))
    }

    @Test(
        "A theme marks a state by width with its emphasized edge, at least thick, against a hairline",
        arguments: [Theme.BorderWidth.thin, .thick]
    )
    func stateWidths(emphasized: Theme.BorderWidth) {
        var borders = Theme.Borders.standard
        borders.emphasized = emphasized
        #expect(borders.stateWidth(isMarked: true) == max(emphasized, .thick))
        #expect(borders.stateWidth(isMarked: false) == .hairline)
    }

    /// A step thinner was half a point to a point at 3x, too slight a cue to tell seen from new without colour.
    @Test(
        "With Differentiate Without Color, seen and new arcs differ by at least a point, at every scale and edge",
        arguments: [1.0, 2.0, 3.0], [Theme.BorderWidth.thin, .thick]
    )
    func differByAPoint(displayScale: CGFloat, emphasized: Theme.BorderWidth) {
        var borders = Theme.Borders.standard
        borders.emphasized = emphasized
        let new = SegmentedRingLook.thickness(isSeen: false, borders: borders, differentiatesWithoutColor: true)
        let seen = SegmentedRingLook.thickness(isSeen: true, borders: borders, differentiatesWithoutColor: true)
        let difference = new.points(displayScale: displayScale) - seen.points(displayScale: displayScale)
        #expect(difference >= 1)
    }

    @Test("Differentiate Without Color reaches the ring through the resolved theme")
    func differentiatesThroughTheTheme() {
        let settings = AccessibilityPreferences(differentiatesWithoutColor: true)
        #expect(ResolvedTheme(theme: .glass, settings: settings).settings.differentiatesWithoutColor)
    }

    /// The ring was hidden and took no words, so every app had to say what it showed, or it was said by colour alone.
    @Test("VoiceOver reads how many items are new, or that all are seen, as the ring's value; it takes no taps")
    func accessibility() {
        let new = SegmentedRingLook.accessibility(seen: [true, false, false])
        #expect(new.englishValue == "2 new")
        #expect(new.element == .ignoringParts)
        #expect(new.label == .own)
        #expect(new.actions.isEmpty)
        #expect(!new.isControl)
        #expect(SegmentedRingLook.accessibility(seen: [false]).englishValue == "1 new")
        #expect(SegmentedRingLook.accessibility(seen: [true, true]).englishValue == "All seen")
        #expect(SegmentedRingLook.accessibility(seen: []) == .hidden)
        #expect(StringCatalogTests.kitWords.isSuperset(of: ["%lld new", "All seen"]))
    }
}
