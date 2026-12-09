import SwiftUI
import Testing
@testable import NamusKitUI

/// The one place the kit turns a text style, a weight, digits and a colour into a font and a colour, for the text
/// roles and for the molecules that style the text they're given.
struct TextLookTests {
    @Test("A look's font is the theme's at its style, with its weight and digits", arguments: [
        Typography.standard,
        Typography(fontFamily: "Inter")
    ])
    func font(typography: Typography) {
        #expect(TextLook(.subheadline).font(in: typography) == typography.font(.subheadline))
        let heavier = typography.font(.subheadline).weight(.semibold)
        #expect(TextLook(.subheadline, weight: .semibold).font(in: typography) == heavier)
        let digits = typography.font(.body).monospacedDigit()
        #expect(TextLook(.body, usesMonospacedDigits: true).font(in: typography) == digits)
    }

    @Test("A look's colour is one of the palette's text colours, or none of its own", arguments: Appearance.allCases)
    func colour(appearance: Appearance) {
        let palette = Theme.glass.palette(for: appearance)
        #expect(TextLook(.body).color(in: palette) == palette.primaryText)
        #expect(TextLook(.body, coloring: .secondary).color(in: palette) == palette.secondaryText)
        for tone in Tone.allCases {
            #expect(TextLook(.body, coloring: .tone(tone)).color(in: palette) == palette[tone].text, "\(tone)")
        }
        #expect(TextLook(.body, coloring: .inherited).color(in: palette) == nil)
    }
}
