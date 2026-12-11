import SwiftUI
import Testing
@testable import NamusKitUI

/// The room a block of text keeps for the marks Devanagari, Tamil and Telugu draw past its lines.
@MainActor
struct TextInkRoomTests {
    @Test(
        "A bare title in each script draws past its frame; with room for its ink, it stays inside",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func keepsInk(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let title = Text(verbatim: sample.title).textRole(.label)
        let width = ScriptRenderingMoleculeTests.narrowWidth
        let bare = try ScriptDrawing.draw(title, textSize: textSize, width: width)
        #expect(bare.overflows, "the script's marks reach past a text's lines")
        let roomy = try ScriptDrawing.draw(title.textInkRoom(), textSize: textSize, width: width)
        #expect(roomy.pixels.isVisible(inside: roomy.frame))
        #expect(!roomy.overflows)
    }

    @Test("It keeps the theme's smallest spacing, grown with the text", arguments: [
        (1, 2), (1.5, 3), (3.1, 6), (0.8, 2)
    ] as [(CGFloat, CGFloat)])
    func length(textScale: CGFloat, length: CGFloat) {
        #expect(TextInkRoomLook.length(spacing: .standard, textScale: textScale) == length)
    }

    @Test("It keeps room only on the edges it's given")
    func edges() throws {
        let label = Text(verbatim: ScriptSample.telugu.label).textRole(.label)
        let bare = try ScriptDrawing.draw(label, textSize: .large)
        let vertical = try ScriptDrawing.draw(label.textInkRoom(.vertical), textSize: .large)
        let all = try ScriptDrawing.draw(label.textInkRoom(), textSize: .large)
        let room = Int(TextInkRoomLook.length(spacing: .standard, textScale: 1)) * ScriptDrawing.scale
        #expect(vertical.frame.height == bare.frame.height + 2 * room)
        #expect(vertical.frame.width == bare.frame.width)
        #expect(all.frame.height == vertical.frame.height)
        #expect(all.frame.width == bare.frame.width + 2 * room)
    }
}
