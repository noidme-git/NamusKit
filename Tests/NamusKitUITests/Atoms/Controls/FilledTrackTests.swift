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
