import SwiftUI
import Testing
@testable import NamusKitUI

/// The room a view keeps where its words meet its edges, so the marks Devanagari, Tamil and Telugu draw past a line's
/// box stay inside the view.
@MainActor
struct TextMarkRoomTests {
    @Test("The room is the theme's smallest spacing, grown as the text grows", arguments: [
        (1, 2), (0.8, 2), (2, 4), (3.1, 6)
    ] as [(CGFloat, CGFloat)])
    func room(textScale: CGFloat, room: CGFloat) {
        #expect(TextMarkRoom.room(spacing: .standard, textScale: textScale) == room)
    }

    @Test("A denser theme's smaller spacing makes the room smaller, never none")
    func density() {
        let compact = Spacing.standard.scaled(by: Theme.Density.compact.scale)
        let room = TextMarkRoom.room(spacing: compact, textScale: 1)
        #expect(room > 0)
        #expect(room <= TextMarkRoom.room(spacing: .standard, textScale: 1))
    }

    /// A bare title's marks pass its frame; with the room, nothing the view draws does.
    @Test("Words that meet a view's edges stay inside it with the room", arguments: ScriptSample.all)
    func keepsMarksInside(sample: ScriptSample) throws {
        func title() -> some View {
            Text(verbatim: sample.title).textRole(.headline).fixedSize(horizontal: false, vertical: true)
        }
        let bare = try ScriptDrawing.draw(title(), textSize: .large, width: 288)
        let roomy = try ScriptDrawing.draw(title().textMarkRoom(), textSize: .large, width: 288)
        #expect(bare.overflows, "the marks pass a bare title's frame")
        #expect(!roomy.overflows)
    }
}
