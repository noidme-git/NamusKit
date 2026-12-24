import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An icon meant to take the colour of the words beside it, such as a countdown's hourglass, was drawn black: it set
/// SwiftUI's `.foreground` as its style, and that is the default colour, not the colour around it. Text in a look that
/// inherits its colour did the same.
@MainActor
struct InheritedForegroundStyleTests {
    /// The colour set around each sample: a green no theme gives.
    private static let surrounding: SRGBColor = 0x008040

    /// How many pixels of `view`, drawn inside a style of ``surrounding``, show `colour`.
    private static func pixels(showing colour: SRGBColor, in view: some View) throws -> Int {
        let image = try #require(OffscreenDrawing.image(of: view.foregroundStyle(Color(surrounding)).theme(.solid)))
        let pixels = try #require(Pixels(image))
        return pixels.count(of: colour, inColumns: 0..<pixels.width)
    }

    @Test("Without a colour, content is drawn in the style around it; with one, in that colour")
    func keepsTheStyleAround() throws {
        let square = Rectangle().frame(width: 24, height: 24)
        let own: SRGBColor = 0xCF001D
        #expect(try Self.pixels(showing: Self.surrounding, in: square.foregroundStyle(orInherited: nil)) > 0)
        #expect(try Self.pixels(showing: own, in: square.foregroundStyle(orInherited: Color(own))) > 0)
        #expect(try Self.pixels(showing: Self.surrounding, in: square.foregroundStyle(orInherited: Color(own))) == 0)
    }

    @Test("An icon that inherits its colour is drawn in the style around it, not the default")
    func icon() throws {
        let icon = Icon(systemImage: "square.fill", coloring: .inherited, textStyle: .largeTitle)
        #expect(try Self.pixels(showing: Self.surrounding, in: icon) > 0)
    }

    @Test("Text in a look that inherits its colour is drawn in the style around it, not the default")
    func text() throws {
        let text = Text(verbatim: "Hiking").textLook(TextLook(.display, textStyle: .largeTitle, coloring: .inherited))
        #expect(try Self.pixels(showing: Self.surrounding, in: text) > 0)
    }
}
