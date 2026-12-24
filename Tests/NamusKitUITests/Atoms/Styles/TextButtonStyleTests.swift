import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The text button: the one owner of "words in a tone people tap", which a section header's and expandable text's
/// actions each drew by hand, so neither dimmed when disabled.
@MainActor
struct TextButtonStyleTests {
    /// The pixels of a button in the style, in the solid theme, light, with the system's Button Shapes setting on or
    /// off.
    static func pixels(
        tone: Tone = .accent,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        showsButtonShapes: Bool = false
    ) throws -> Pixels {
        let view = Button(role: role) {} label: {
            Text(verbatim: "See All")
        }
        .buttonStyle(TextButtonStyle(tone: tone))
        .disabled(!isEnabled)
        .padding(4)
        .theme(.solid)
        .environment(\.colorScheme, .light)
        .environment(\._accessibilityShowButtonShapes, showsButtonShapes)
        return try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
    }

    static let palette = Theme.solid.palette(for: .light)

    @Test("Its words are in the tone's text colour, and a destructive role's in danger")
    func tone() throws {
        let accent = try Self.pixels()
        #expect(accent.count(of: Self.palette.accent.text, inColumns: 0..<accent.width) > 0)
        let success = try Self.pixels(tone: .success)
        #expect(success.count(of: Self.palette.success.text, inColumns: 0..<success.width) > 0)
        let destructive = try Self.pixels(role: .destructive)
        #expect(destructive.count(of: Self.palette.danger.text, inColumns: 0..<destructive.width) > 0)
        #expect(destructive.count(of: Self.palette.accent.text, inColumns: 0..<destructive.width) == 0)
    }

    @Test("Disabled, its words turn to the secondary text colour, as every borderless kit button's do")
    func disabled() throws {
        let pixels = try Self.pixels(isEnabled: false)
        #expect(pixels.count(of: Self.palette.accent.text, inColumns: 0..<pixels.width) == 0)
        #expect(pixels.count(of: Self.palette.secondaryText, inColumns: 0..<pixels.width) > 0)
    }

    @Test("Its label is read as the system reads a button's, and takes taps over the minimum area")
    func label() {
        let button = Button(String("See All")) {}.buttonStyle(TextButtonStyle())
        #expect(AppliedAccessibilityReading.values(in: button).contains(ButtonChromeLook.labelAccessibility))
    }

    /// With Button Shapes on, the words still looked like any tinted text: only colour and weight said they were a
    /// button.
    @Test("With Button Shapes on, its words are underlined in their colour; off, they aren't", arguments: [true, false])
    func buttonShapes(isEnabled: Bool) throws {
        let colour = isEnabled ? Self.palette.accent.text : Self.palette.secondaryText
        let plain = try Self.pixels(isEnabled: isEnabled)
        let shaped = try Self.pixels(isEnabled: isEnabled, showsButtonShapes: true)
        let words = try #require(plain.span(of: colour))
        #expect(plain.longestRun(of: colour) < words.count / 2, "no line runs under the words")
        let line = shaped.longestRun(of: colour)
        #expect(line >= words.count * 9 / 10, "a line in the words' colour runs under them: \(line) of \(words.count)")
    }
}

private extension Pixels {
    /// The columns from the first to the last that show `colour`; nil where none does.
    func span(of colour: SRGBColor) -> ClosedRange<Int>? {
        let columns = (0..<width).filter { column in
            (0..<height).contains { row in shows(colour, column: column, row: row) }
        }
        guard let first = columns.first, let last = columns.last else { return nil }
        return first...last
    }

    /// The most pixels side by side in one row that show `colour`.
    func longestRun(of colour: SRGBColor) -> Int {
        (0..<height).map { row in
            var longest = 0
            var run = 0
            for column in 0..<width {
                run = shows(colour, column: column, row: row) ? run + 1 : 0
                longest = max(longest, run)
            }
            return longest
        }.max() ?? 0
    }
}
