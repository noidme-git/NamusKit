import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct FilledTrackTests {
    @Test("The filled part is kept within the track", arguments: [
        (-0.5...0.4, 0.0...0.4), (0.2...1.5, 0.2...1.0), (1.2...1.5, 1.0...1.0), (-2.0 ... -1.0, 0.0...0.0),
        (0.25...0.75, 0.25...0.75)
    ])
    func span(filled: ClosedRange<Double>, expected: ClosedRange<Double>) {
        #expect(TrackLook.span(filled) == expected)
    }

    /// A range with a bound that isn't a number traps in a debug build, as soon as it's made, so the share is checked
    /// on its own.
    @Test("A share is kept within the track, and one that isn't a number counts as the track's start", arguments: [
        (-0.5, 0.0), (0.0, 0.0), (0.4, 0.4), (1.0, 1.0), (1.5, 1.0), (.infinity, 1.0), (-.infinity, 0.0), (.nan, 0.0)
    ])
    func share(value: Double, expected: Double) {
        #expect(TrackLook.share(value) == expected)
    }

    @Test("The filled part is the tone's text colour, or the kit's disabled colour while disabled",
          arguments: Tone.allCases)
    func fillColour(tone: Tone) {
        let palette = Theme.glass.palette(for: .light)
        #expect(TrackLook.fill(tone: tone, isEnabled: true, in: palette) == palette[tone].text)
        #expect(TrackLook.fill(tone: tone, isEnabled: false, in: palette) == palette.secondaryText)
    }

    @Test("The filled part shows on every surface, in every tone, for every brand and appearance")
    func fillShows() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for isEnabled in [true, false] {
                    let colour = TrackLook.fill(tone: tone, isEnabled: isEnabled, in: testCase.palette)
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), on \(surface): \(ratio)")
                    }
                }
            }
        }
    }
}

/// The track's thickness was the kit's own 4 points: no theme or part of an app could change it.
struct FilledTrackThicknessTests {
    @Test("A track is 4 points thick, and thickens with the text up to half as thick again", arguments: [
        (1, 4), (1.5, 6), (3, 6)
    ] as [(CGFloat, CGFloat)])
    func standardThickness(textScale: CGFloat, expected: CGFloat) {
        #expect(TrackLook.thickness(FilledTrackTokens(), textScale: textScale) == expected)
    }

    @Test("Its tokens' thickness thickens with the text as the standard one does", arguments: [
        (1, 10), (1.5, 15), (2, 15)
    ] as [(CGFloat, CGFloat)])
    func tokensThickness(textScale: CGFloat, expected: CGFloat) {
        #expect(TrackLook.thickness(FilledTrackTokens(thickness: 10), textScale: textScale) == expected)
    }

    @Test("A thickness below 0, or not a number, draws no track", arguments: [-3, CGFloat.nan])
    func thicknessFloor(token: CGFloat) {
        #expect(TrackLook.thickness(FilledTrackTokens(thickness: token), textScale: 1) == 0)
    }

    @Test(
        "A track is drawn 4 points thick at every density, and as thick as its tokens say at every density",
        arguments: Theme.Density.allCases
    )
    @MainActor
    func drawn(density: Theme.Density) throws {
        func height(_ tokens: FilledTrackTokens) throws -> Int {
            var theme = Theme.solid
            theme.density = density
            let track = FilledTrack(filled: 0...0.4)
                .frame(width: 120)
                .componentTokens(\.filledTrack, tokens)
                .theme(theme)
            return try #require(OffscreenDrawing.image(of: track, scale: 1)).height
        }
        #expect(try height(FilledTrackTokens()) == 4)
        #expect(try height(FilledTrackTokens(thickness: 10)) == 10)
    }
}
