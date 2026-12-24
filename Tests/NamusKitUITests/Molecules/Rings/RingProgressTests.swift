import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct RingProgressTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 1_000.25)

    @Test("A determinate ring fills to its value, kept within 0 and 1, and always shows a short arc", arguments: [
        (0.0, RingProgressLook.minimumVisibleShare), (0.4, 0.4), (1.0, 1.0), (1.7, 1.0), (-0.5, 0.02), (.nan, 0.02)
    ])
    func determinate(fraction: Double, end: Double) throws {
        for motion in Theme.MotionStyle.allCases {
            let spans = RingProgressLook.spans(fraction: fraction, at: Self.date, motion: motion)
            #expect(spans.count == 1)
            let span = try #require(spans.first)
            #expect(span.lowerBound == 0)
            #expect(abs(span.upperBound - end) < 1e-12)
            #expect(!RingProgressLook.isTurning(fraction: fraction, motion: motion))
        }
    }

    @Test("An indeterminate ring is a quarter arc that turns once a second")
    func indeterminate() throws {
        let spans = RingProgressLook.spans(fraction: nil, at: Self.date, motion: .standard)
        #expect(spans.count == 1)
        let span = try #require(spans.first)
        #expect(abs(span.lowerBound - 0.25) < 1e-9)
        #expect(abs(span.upperBound - span.lowerBound - RingProgressLook.indeterminateShare) < 1e-12)
        let later = Self.date.addingTimeInterval(RingProgressLook.turnDuration / 2)
        #expect(abs(RingProgressLook.turn(at: later) - 0.75) < 1e-9)
        let aTurnLater = Self.date.addingTimeInterval(RingProgressLook.turnDuration)
        #expect(abs(RingProgressLook.turn(at: aTurnLater) - RingProgressLook.turn(at: Self.date)) < 1e-9)
        #expect(RingProgressLook.turn(at: Date(timeIntervalSinceReferenceDate: -0.25)) >= 0)
    }

    @Test("Where motion is reduced, an indeterminate ring stands still", arguments: [
        Theme.MotionStyle.calm, .standard, .expressive
    ])
    func reducedMotion(motion: Theme.MotionStyle) {
        #expect(RingProgressLook.isTurning(fraction: nil, motion: motion))
        #expect(!RingProgressLook.isTurning(fraction: nil, motion: .reduced))
        let later = Self.date.addingTimeInterval(RingProgressLook.turnDuration / 3)
        #expect(
            RingProgressLook.spans(fraction: nil, at: Self.date, motion: .reduced)
                == RingProgressLook.spans(fraction: nil, at: later, motion: .reduced)
        )
        // Reduce Motion reaches the ring through the resolved theme.
        var theme = Theme.glass
        theme.motion = motion
        let resolved = ResolvedTheme(theme: theme, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(!RingProgressLook.isTurning(fraction: nil, motion: resolved.motion))
    }

    /// The percentage itself is a ``PercentReading``, a whole percentage rounded down, which `PercentReadingTests`
    /// checks in full; this reads it in English.
    @Test("VoiceOver reads the ring as one element, by its label, then a whole percentage, and hears it changes often",
          arguments: [(0.0, "0%"), (0.4, "40%"), (0.996, "99%"), (1.0, "100%")])
    func determinateReading(fraction: Double, spoken: String) {
        let accessibility = RingProgressLook.accessibility(fraction: fraction)
        #expect(accessibility.element == .combined)
        #expect(accessibility.label == .own, "the progress view's own label")
        #expect(accessibility.value == PercentReading.spokenValue(fraction))
        #expect(accessibility.englishValue == spoken)
        #expect(accessibility.traits == .updatesFrequently)
        #expect(!accessibility.isHidden)
        #expect(accessibility.actions.isEmpty)
        #expect(!accessibility.isControl)
    }

    /// The current value's label was hidden by a modifier of its own, outside the seam, so a ring that read it into
    /// its element, and so said the percentage twice, failed nothing.
    @Test("Drawn, the ring applies its one element, and its current value's label is left out of it")
    @MainActor
    func drawnReading() {
        let ring = ProgressView(value: 0.4) {
            Text(verbatim: "Sending")
        } currentValueLabel: {
            Text(verbatim: "40%")
        }
        .progressViewStyle(.ring)
        let applied = AppliedAccessibilityReading.values(in: ring)
        #expect(applied.contains(RingProgressLook.accessibility(fraction: 0.4)))
        #expect(applied.contains(RingValueLabel<Text>.accessibility))
        #expect(RingValueLabel<Text>.accessibility.isHidden)
        let withoutValueLabel = AppliedAccessibilityReading.values(
            in: ProgressView(value: 0.4) { Text(verbatim: "Sending") }.progressViewStyle(.ring)
        )
        #expect(withoutValueLabel == [RingProgressLook.accessibility(fraction: 0.4)], "only the value's label hides")
    }

    @Test("Without a fraction, VoiceOver reads \"In progress\", from the kit's own words")
    func indeterminateReading() {
        let accessibility = RingProgressLook.accessibility(fraction: nil)
        #expect(accessibility.value == InProgressAnnouncement.value)
        #expect(accessibility.englishValue == "In progress")
        #expect(accessibility.traits == .updatesFrequently)
        #expect(StringCatalogTests.kitWords.contains("In progress"))
    }

    /// A hold set its progress to 1 in a two-second linear animation, and the ring's own spring replaced it: the ring
    /// showed full long before the hold acted.
    @Test("A value that moves in an animation of its own moves in it; others ease in the theme's motion")
    func followsTheCallersAnimation() {
        let hold = Animation.linear(duration: 2)
        for motion in Theme.MotionStyle.allCases {
            #expect(RingProgressLook.animation(for: Transaction(animation: hold), motion: motion) == hold)
            #expect(RingProgressLook.animation(for: Transaction(), motion: motion) == motion.animation(.standard))
            var still = Transaction()
            still.disablesAnimations = true
            #expect(RingProgressLook.animation(for: still, motion: motion) == nil)
        }
    }

    @Test("The arc stands out on every surface in every tone, and while disabled")
    func arcContrast() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for isEnabled in [true, false] {
                    let colour = TrackLook.fill(tone: tone, isEnabled: isEnabled, in: testCase.palette)
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), \(isEnabled): \(ratio)")
                    }
                }
            }
        }
    }

    /// The ring knew only the screen's surfaces: on a screen in a tone's fill, such as a start-up screen in the brand's
    /// colour, its neutral track and its arc in the tone's text colour were drawn on a colour they aren't made for.
    @Test("On a tone's fill, the arc stands out from its track, and the arc and labels read on the fill, in every tone")
    func onFillContrast() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                let colors = testCase.palette[tone]
                let track = colors.onFill.composited(over: colors.fill, opacity: RingProgressLook.onFillTrackOpacity)
                #expect(track != colors.fill, "\(testCase.name), \(tone): the track shows on the fill")
                let arcOnTrack = colors.onFill.contrastRatio(with: track)
                #expect(testCase.nonText.isMet(by: arcOnTrack), "\(testCase.name), \(tone): \(arcOnTrack)")
                let onFill = colors.onFill.contrastRatio(with: colors.fill)
                #expect(testCase.text.isMet(by: onFill), "\(testCase.name), \(tone): the labels \(onFill)")
            }
        }
    }

    /// The labels below and inside the ring took the quieter and main text colours, which aren't made for a fill.
    /// Words this small are drawn with no pixel wholly covered, so they're found as mixes of the two colours.
    @Test("Drawn on the accent's fill, the arc and the labels take the colour that reads on it, over a faint track")
    @MainActor
    func drawnOnFill() throws {
        let colors = Theme.solid.palette(for: .light).accent
        let track = colors.onFill.composited(over: colors.fill, opacity: RingProgressLook.onFillTrackOpacity)
        let bare = try Self.onFillPixels(ProgressView(value: 0.25))
        let labelled = try Self.onFillPixels(ProgressView(value: 0.25) {
            Text(verbatim: "Starting")
        } currentValueLabel: {
            Text(verbatim: "25%")
        })
        let arc = bare.count(of: colors.onFill, inColumns: 0..<bare.width)
        #expect(arc > 0, "the arc")
        #expect(bare.count(of: track, inColumns: 0..<bare.width) > arc, "the faint whole track")
        let mixes = labelled.mixes(of: colors.onFill, over: colors.fill)
        #expect(!mixes.contains(nil), "nothing in another colour: no neutral track, no text colour")
        func strong(_ mixes: [Double?]) -> Int {
            mixes.count { ($0 ?? 0) >= 0.5 }
        }
        let words = strong(mixes) - strong(bare.mixes(of: colors.onFill, over: colors.fill))
        #expect(words > 30, "the labels' words, in the on-fill colour: \(words)")
    }

    @Test("Disabled on a fill, the arc fades to the theme's disabled opacity over its track")
    @MainActor
    func drawnOnFillDisabled() throws {
        let colors = Theme.solid.palette(for: .light).accent
        let track = colors.onFill.composited(over: colors.fill, opacity: RingProgressLook.onFillTrackOpacity)
        let faded = colors.onFill.composited(over: track, opacity: Theme.solid.opacities.disabled)
        let pixels = try Self.onFillPixels(ProgressView(value: 0.25).disabled(true))
        #expect(pixels.count(of: colors.onFill, inColumns: 0..<pixels.width) == 0)
        #expect(pixels.count(of: faded, inColumns: 0..<pixels.width) > 0)
    }

    /// The pixels of `progress` drawn as a ring on the accent's fill, in the solid theme, light.
    @MainActor
    private static func onFillPixels(_ progress: some View) throws -> Pixels {
        let view = progress
            .progressViewStyle(.ring(onFill: .accent))
            .padding(8)
            .background(Color(Theme.solid.palette(for: .light).accent.fill))
            .theme(.solid)
            .environment(\.colorScheme, .light)
        return try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
    }

    /// A still quarter arc at the top was what a determinate 25% draws, so with Reduce Motion a task of unknown length
    /// read as a quarter done.
    @Test("A still indeterminate ring is evenly spaced dashes, a picture no value draws", arguments: [
        0.0, 0.02, 0.125, 0.25, 0.5, 0.0625, 1.0
    ])
    func stillRingIsNoValue(fraction: Double) {
        let still = RingProgressLook.spans(fraction: nil, at: Self.date, motion: .reduced)
        #expect(still != RingProgressLook.spans(fraction: fraction, at: Self.date, motion: .reduced))
        #expect(still.count == RingProgressLook.stillDashCount)
        #expect(still.count > 1, "a value is always one arc")
        let share = 1 / Double(RingProgressLook.stillDashCount)
        for (index, dash) in still.enumerated() {
            #expect(abs(dash.lowerBound - Double(index) * share) < 1e-12)
            #expect(abs(dash.upperBound - dash.lowerBound - share / 2) < 1e-12, "dashes and gaps are equal")
        }
    }
}

private extension Pixels {
    /// How far each pixel, row by row, is mixed from `bottom` towards `top`, 0 to 1, as `top` drawn over `bottom` at
    /// part coverage or opacity blends; nil where a pixel isn't such a mix, within colour management's rounding.
    func mixes(of top: SRGBColor, over bottom: SRGBColor) -> [Double?] {
        func channels(_ colour: SRGBColor) -> [Double] {
            [Double(colour.red), Double(colour.green), Double(colour.blue)]
        }
        let start = channels(bottom)
        let end = channels(top)
        // The channel that changes most measures the mix; the others must agree with it.
        let widest = (0..<3).max { abs(end[$0] - start[$0]) < abs(end[$1] - start[$1]) } ?? 0
        guard end[widest] != start[widest] else { return [] }
        return (0..<height).flatMap { row in
            (0..<width).map { column -> Double? in
                let pixel = channels(colour(column: column, row: row).colour)
                let mix = (pixel[widest] - start[widest]) / (end[widest] - start[widest])
                let agrees = (0..<3).allSatisfy { abs(start[$0] + mix * (end[$0] - start[$0]) - pixel[$0]) <= 3 }
                return agrees && (-0.02...1.02).contains(mix) ? min(max(mix, 0), 1) : nil
            }
        }
    }
}
