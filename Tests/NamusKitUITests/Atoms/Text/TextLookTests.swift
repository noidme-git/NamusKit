import SwiftUI
import Testing
@testable import NamusKitUI

/// The one place the kit turns a role, a text style, digits and a colour into a font and a colour, for the text roles
/// and for the views that style the text they're given.
struct TextLookTests {
    @Test("A look's font is the theme's at its style, in the weight the theme's type gives its role", arguments: [
        Typography.standard,
        Typography(fontFamily: "Inter")
    ])
    func font(typography: Typography) {
        #expect(TextLook(.body, textStyle: .subheadline).font(in: typography) == typography.font(.subheadline))
        let heavier = typography.font(.subheadline).weight(.semibold)
        #expect(TextLook(.emphasis, textStyle: .subheadline).font(in: typography) == heavier)
        let digits = typography.font(.body).monospacedDigit()
        #expect(TextLook(.body, usesMonospacedDigits: true).font(in: typography) == digits)
    }

    @Test("A look starts from its role's style, digits and colour, and changes only what it's given")
    func startsFromItsRole() {
        let price = TextLook(.price)
        #expect(price.textStyle == .body && price.usesMonospacedDigits && price.coloring == .primary)
        let caption = TextLook(.caption, textStyle: .footnote)
        #expect(caption.textStyle == .footnote && caption.coloring == .secondary && caption.role == .caption)
        #expect(TextLook(.label, coloring: .inherited).coloring == .inherited)
        #expect(TextRole.title.look == TextLook(.title))
    }

    @Test("A look's weight is the theme's for its role, so changing it there changes every view in the role")
    func weightFromTheTheme() {
        let bold = Typography(weights: [.label: .bold])
        let label = TextLook.controlLabel(.body)
        #expect(label.font(in: bold) == bold.font(.body).weight(.bold))
        #expect(label.font(in: .standard) == Typography.standard.font(.body).weight(.semibold))
        #expect(TextLook.markLabel.font(in: bold) == bold.font(.caption).weight(.bold).monospacedDigit())
    }

    @Test("A fixed-size look keeps its size, in its role's weight")
    func fixedSize() {
        let look = TextLook(.label, pointSize: 20, coloring: .inherited)
        #expect(look.font(in: .standard) == Typography.standard.font(size: 20, weight: .semibold))
        let regular = Typography.standard.font(size: 20, weight: .regular)
        #expect(TextLook(.body, pointSize: 20).font(in: .standard) == regular)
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
