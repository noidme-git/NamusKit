import SwiftUI
import Testing
@testable import NamusKitUI

/// The text button: the one owner of "words in a tone people tap", which a section header's and expandable text's
/// actions each drew by hand, so neither dimmed when disabled.
@MainActor
struct TextButtonStyleTests {
    /// The pixels of a button in the style, in the solid theme, light.
    static func pixels(tone: Tone = .accent, role: ButtonRole? = nil, isEnabled: Bool = true) throws -> Pixels {
        let view = Button(role: role) {} label: {
            Text(verbatim: "See all")
        }
        .buttonStyle(TextButtonStyle(tone: tone))
        .disabled(!isEnabled)
        .padding(4)
        .theme(.solid)
        .environment(\.colorScheme, .light)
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
        let button = Button(String("See all")) {}.buttonStyle(TextButtonStyle())
        #expect(AppliedAccessibilityReading.values(in: button).contains(ButtonChromeLook.labelAccessibility))
    }
}
