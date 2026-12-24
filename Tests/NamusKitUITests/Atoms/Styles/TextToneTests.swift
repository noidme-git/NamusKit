import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Which colours a tone takes the place of: the theme's plain text colours, and nothing a look chose on purpose.
struct TextToneTests {
    @Test("A tone takes the place of the main and the quieter text colour", arguments: Tone.allCases)
    func replacesPlainColours(tone: Tone) {
        #expect(TextLook(.headline).toned(tone).coloring == .tone(tone))
        #expect(TextLook(.caption).toned(tone).coloring == .tone(tone))
        #expect(TextLook(.body, coloring: .secondary).toned(tone).coloring == .tone(tone))
    }

    /// A danger line stays danger under a container's success, and a button's label keeps the colour its fill gives
    /// it, which is the colour that reads on that fill.
    @Test("A tone of the look's own and a control's colour stay", arguments: Tone.allCases)
    func keepsChosenColours(tone: Tone) {
        #expect(TextLook(.danger).toned(tone).coloring == .tone(.danger))
        #expect(TextLook(.body, coloring: .tone(.accent)).toned(tone).coloring == .tone(.accent))
        #expect(TextLook.controlLabel(.body).toned(tone).coloring == .inherited)
        #expect(TextLook.markLabel.toned(tone).coloring == .inherited)
    }

    @Test("Without a tone, and in everything but its colour, a look stays as it was")
    func changesOnlyTheColour() {
        #expect(TextLook(.headline).toned(nil) == TextLook(.headline))
        let price = TextLook(.price).toned(.success)
        #expect(price.role == .price && price.textStyle == .body && price.usesMonospacedDigits)
        #expect(price.font(in: .standard) == TextLook(.price).font(in: .standard))
    }
}

/// The tone as it's drawn, found by its colour, in every built-in theme. The words are drawn on nothing, so every
/// pixel of them shows the colour they're drawn in.
@MainActor
struct TextToneDrawingTests {
    static let words = "Kq3 Arriving"

    /// `view` drawn in `family`, light, at `contrast`, as Reduce Transparency draws it.
    static func drawn(
        _ view: some View,
        in family: Theme.Family,
        contrast: ColorSchemeContrast = .standard
    ) throws -> Pixels {
        let framed = view
            .padding(8)
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\._colorSchemeContrast, contrast)
            .environment(\._accessibilityReduceTransparency, true)
        let image = try #require(OffscreenDrawing.image(of: framed, scale: 2))
        return try #require(Pixels(image))
    }

    /// How many pixels of `pixels` show `colour`.
    static func count(of colour: SRGBColor, in pixels: Pixels) -> Int {
        pixels.count(of: colour, inColumns: 0..<pixels.width)
    }

    /// The call a status line makes: `.textRole(.headline).textTone(.success)`, where the role, inside, sets its own
    /// colour first.
    @Test("The words take the tone, whichever side of the role it's given", arguments: Theme.Family.allCases)
    func eitherSideOfTheRole(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        for tone in Tone.allCases {
            let after = try Self.drawn(Text(verbatim: Self.words).textRole(.headline).textTone(tone), in: family)
            let before = try Self.drawn(Text(verbatim: Self.words).textTone(tone).textRole(.headline), in: family)
            for pixels in [after, before] {
                #expect(Self.count(of: palette[tone].text, in: pixels) > 0, "\(family), \(tone)")
                #expect(Self.count(of: palette.primaryText, in: pixels) == 0, "\(family), \(tone)")
            }
        }
    }

    @Test("Words with no role, and every line below a tone, take it", arguments: Theme.Family.allCases)
    func plainWordsAndLinesBelow(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let plain = try Self.drawn(Text(verbatim: Self.words).textTone(.warning), in: family)
        #expect(Self.count(of: palette[.warning].text, in: plain) > 0)
        let lines = VStack {
            Text(verbatim: Self.words).textRole(.headline)
            Text(verbatim: Self.words).textRole(.secondary)
        }
        let toned = try Self.drawn(lines.textTone(.success), in: family)
        #expect(Self.count(of: palette[.success].text, in: toned) > 0)
        #expect(Self.count(of: palette.primaryText, in: toned) == 0)
        #expect(Self.count(of: palette.secondaryText, in: toned) == 0)
    }

    @Test("A role with a tone of its own and a button's label keep their colours", arguments: Theme.Family.allCases)
    func chosenColoursStay(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let danger = try Self.drawn(Text(verbatim: Self.words).textRole(.danger).textTone(.success), in: family)
        #expect(Self.count(of: palette[.danger].text, in: danger) > 0)
        #expect(Self.count(of: palette[.success].text, in: danger) == 0)
        let button = Button {} label: { Text(verbatim: Self.words) }
            .buttonStyle(.primary)
            .textTone(.warning)
        let drawnButton = try Self.drawn(button, in: family)
        #expect(Self.count(of: palette[.accent].onFill, in: drawnButton) > 0)
        #expect(Self.count(of: palette[.warning].text, in: drawnButton) == 0)
    }

    @Test("Under Increase Contrast the words take the tone's stronger colour", arguments: Theme.Family.allCases)
    func increasedContrast(family: Theme.Family) throws {
        let increased = family.theme.palette(for: Appearance(colorScheme: .light, contrast: .increased))
        let pixels = try Self.drawn(
            Text(verbatim: Self.words).textRole(.headline).textTone(.success),
            in: family,
            contrast: .increased
        )
        #expect(Self.count(of: increased[.success].text, in: pixels) > 0)
        #expect(Self.count(of: increased.primaryText, in: pixels) == 0)
    }

    @Test("A tone gives VoiceOver nothing: the words read themselves")
    func addsNothingToRead() {
        let applied = AppliedAccessibilityReading.values(in: Text(verbatim: Self.words).textTone(.success))
        #expect(applied.isEmpty)
    }
}
