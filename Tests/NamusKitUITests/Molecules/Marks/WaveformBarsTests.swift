import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A clip's bars: how levels become bars, which have played, their sizes and colours, and the side they play from.
struct WaveformBarsTests {
    static func levels(_ bars: [WaveformBar]) -> [Double] {
        bars.map(\.level)
    }

    @Test("A clip's levels are resampled to the bars that fit, each the loudest of its stretch")
    func resampling() {
        #expect(Self.levels(WaveformLevels.bars([0.1, 0.9, 0.2, 0.4], count: 2, isLive: false)) == [0.9, 0.4])
        #expect(Self.levels(WaveformLevels.bars([0.1, 0.9], count: 4, isLive: false)) == [0.1, 0.1, 0.9, 0.9])
        #expect(Self.levels(WaveformLevels.bars([], count: 3, isLive: false)) == [0, 0, 0])
        #expect(WaveformLevels.bars([0.5], count: 0, isLive: false).isEmpty)
        let slots = WaveformLevels.bars(Array(repeating: 0.5, count: 7), count: 3, isLive: false).map(\.slot)
        #expect(slots == [0, 1, 2])
    }

    @Test("Levels outside 0 to 1 are kept inside it, and levels that aren't numbers are silent")
    func cleaning() {
        let bars = WaveformLevels.bars([-1, 2, .nan, .infinity], count: 4, isLive: false)
        #expect(Self.levels(bars) == [0, 1, 0, 1])
    }

    @Test("A recording shows its latest levels, one a bar, arriving at the trailing end")
    func live() {
        let full = WaveformLevels.bars([0.1, 0.2, 0.3, 0.4, 0.5], count: 3, isLive: true)
        #expect(Self.levels(full) == [0.3, 0.4, 0.5])
        #expect(full.map(\.slot) == [0, 1, 2])
        let starting = WaveformLevels.bars([0.7, 0.8], count: 4, isLive: true)
        #expect(starting.map(\.slot) == [2, 3])
        #expect(starting.allSatisfy { $0.isPlayed(at: 1) })
    }

    @Test("A bar has played once the played share reaches its middle")
    func played() {
        let bars = WaveformLevels.bars(Array(repeating: 1, count: 4), count: 4, isLive: false)
        #expect(bars.map { $0.isPlayed(at: 0.5) } == [true, true, false, false])
        #expect(bars.map { $0.isPlayed(at: 0) } == [false, false, false, false])
        #expect(bars.map { $0.isPlayed(at: 1) } == [true, true, true, true])
    }

    @Test("Bars and gaps come from the theme's density; a silent bar is a dot; height grows up to twice", arguments: [
        Theme.Density.compact, .regular, .comfortable
    ])
    func sizes(density: Theme.Density) {
        let metrics = WaveformMetrics(spacing: density.spacing, textScale: 1)
        #expect(metrics.barWidth == density.spacing.xSmall * WaveformMetrics.barWidthToSpacing)
        #expect(metrics.gap == density.spacing.xxSmall)
        #expect(metrics.barCount(in: 0) == 1)
        #expect(metrics.barCount(in: metrics.barWidth * 10 + metrics.gap * 9) == 10)
        let silent = metrics.rect(of: WaveformBar(slot: 2, slotCount: 10, level: 0), height: metrics.height)
        #expect(silent.height == metrics.barWidth)
        #expect(silent.minX == 2 * (metrics.barWidth + metrics.gap))
        #expect(silent.midY == metrics.height / 2)
        let loud = metrics.rect(of: WaveformBar(slot: 0, slotCount: 10, level: 1), height: metrics.height)
        #expect(loud.height == metrics.height)
        let largest = WaveformMetrics(spacing: density.spacing, textScale: 3.1).height
        #expect(largest == WaveformMetrics.growth.scaled(Typography.pointSize(of: .body) * 1.6, textScale: 2))
        #expect(WaveformMetrics.growth == .twice)
    }

    @Test("Bars have round ends where controls are capsules, and the small corners elsewhere")
    func shapes() {
        #expect(WaveformMetrics.barShape(width: 3, corners: .rounded) == .capsule)
        #expect(WaveformMetrics.barShape(width: 3, corners: .sharp) == .roundedRectangle(radius: 1.5))
        #expect(WaveformMetrics.barShape(width: 8, corners: .sharp) == .roundedRectangle(radius: 2))
    }

    @Test("Played and unplayed bars read on every surface and bubble; without colour, the unplayed are outlines",
          arguments: Theme.Family.allCases)
    func look(family: Theme.Family) {
        let theme = family.theme(brand: Brand(accent: 0x84CC16, tintsSurfaces: true))
        for appearance in Appearance.allCases {
            let palette = theme.palette(for: appearance)
            let look = WaveformLook(palette: palette, outlinesUnplayed: false, outlineWidth: 1)
            #expect(look.played == palette.accent.text && look.unplayed == palette.icon)
            let increased = appearance.isIncreasedContrast || family == .highContrast
            let needed: ContrastRequirement = increased ? .enhancedLargeText : .nonText
            let backgrounds = PersonColor.neutralSurfaces(of: palette)
                + BubbleSurfaceTests.bubbles.flatMap {
                    BubbleSurfaceTests.backgrounds($0, theme: theme, appearance: appearance)
                }
            for background in backgrounds {
                #expect(needed.isMet(by: look.played.contrastRatio(with: background)), "\(family), \(appearance)")
                #expect(needed.isMet(by: look.unplayed.contrastRatio(with: background)), "\(family), \(appearance)")
            }
        }
        #expect(WaveformLook(palette: Theme.glass.palette, outlinesUnplayed: true, outlineWidth: 1).outlinesUnplayed)
    }

    @Test("VoiceOver skips the bars: the player is the element")
    @MainActor
    func reading() {
        #expect(WaveformBars.accessibility == .hidden)
    }

    /// Right to left was claimed, not drawn: the played bars must fill from the leading edge in either direction.
    @Test("A quarter played fills the bars from the leading edge: the left, and the right in a right-to-left layout",
          arguments: [LayoutDirection.leftToRight, .rightToLeft])
    @MainActor
    func playsFromTheLeadingEdge(direction: LayoutDirection) throws {
        let width = 200
        let view = WaveformBars(levels: Array(repeating: 1, count: 40), progress: 0.25)
            .frame(width: CGFloat(width))
            .theme(.solid)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: view))
        try #require(image.width % width == 0, "drawn at a fractional scale: \(image.width) pixels")
        let pixels = try #require(Pixels(image))
        let played = Theme.solid.palette(for: .light).accent.text
        // Every bar is full height, so the middle row crosses each one.
        let columns = pixels.columns(in: pixels.height / 2, drawnIn: played)
        let half = pixels.width / 2
        #expect(!columns.isEmpty, "no played bar was drawn")
        if direction == .leftToRight {
            #expect(columns.allSatisfy { $0 < half }, "\(columns)")
        } else {
            #expect(columns.allSatisfy { $0 >= half }, "\(columns)")
        }
    }
}
