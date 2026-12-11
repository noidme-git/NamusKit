import SwiftUI
import Testing
@testable import NamusKitUI

/// The room a view keeps where its words meet its edges, so the marks Devanagari, Tamil and Telugu draw past a line's
/// box stay inside the view.
@MainActor
struct TextMarkRoomTests {
    @Test("The room is the theme's smallest spacing, grown as the text grows", arguments: [
        (1, 2), (0.8, 2), (1.5, 3), (2, 4), (3.1, 6)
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

    @Test(
        "A label in each script stays inside a narrow view with the room, at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func keepsMarksInsideAtEverySize(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let label = Text(verbatim: sample.title).textRole(.label)
        let width = ScriptRenderingTests.narrowWidth
        let bare = try ScriptDrawing.draw(label, textSize: textSize, width: width)
        #expect(bare.overflows, "the script's marks reach past a text's lines")
        let roomy = try ScriptDrawing.draw(label.textMarkRoom(), textSize: textSize, width: width)
        #expect(roomy.pixels.isVisible(inside: roomy.frame))
        #expect(!roomy.overflows)
    }

    @Test("Wrapped lines keep twice the room an edge keeps between them, grown as it is", arguments: [1, 1.5, 3.1])
    func lineSpacing(textScale: CGFloat) {
        let room = TextMarkRoom.room(spacing: .standard, textScale: textScale)
        #expect(TextMarkLineSpacing.spacing(spacing: .standard, textScale: textScale) == 2 * room)
    }

    /// A column's title and a cell's value in one text, wrapped on a narrow phone: in Telugu, the marks under the
    /// title's first line meet those over the value, which starts the next line.
    @Test("A text of two parts that wraps keeps its lines apart with the room", arguments: ScriptSample.all)
    func keepsLinesApart(sample: ScriptSample) throws {
        func headed(_ title: Text) -> Text {
            Text("\(title): \(Text(verbatim: sample.name))")
        }
        func overlap(spaced: Bool) throws -> Int {
            func drawn(_ title: Text) throws -> ScriptDrawing.Drawn {
                let line = headed(title).textRole(.body).fixedSize(horizontal: false, vertical: true)
                let width = ScriptRenderingTests.narrowWidth - 16
                return spaced
                    ? try ScriptDrawing.draw(line.textMarkLineSpacing(), textSize: .large, width: width)
                    : try ScriptDrawing.draw(line, textSize: .large, width: width)
            }
            let shown = try drawn(Text(verbatim: sample.title))
            let hidden = try drawn(Text(verbatim: sample.title).foregroundStyle(Color.clear))
            return ScriptDrawing.titlePixels(shown: shown, hidden: hidden).overlapping
        }
        if sample.language == ScriptSample.telugu.language {
            #expect(try overlap(spaced: false) > ScriptDrawing.noticeableDifference, "the lines' marks meet")
        }
        #expect(try overlap(spaced: true) <= ScriptDrawing.noticeableDifference)
    }

    @Test("It keeps room only on the edges it's given")
    func edges() throws {
        let label = Text(verbatim: ScriptSample.telugu.label).textRole(.label)
        let bare = try ScriptDrawing.draw(label, textSize: .large)
        let vertical = try ScriptDrawing.draw(label.textMarkRoom(.vertical), textSize: .large)
        let all = try ScriptDrawing.draw(label.textMarkRoom(), textSize: .large)
        let room = Int(TextMarkRoom.room(spacing: .standard, textScale: 1)) * ScriptDrawing.scale
        #expect(vertical.frame.height == bare.frame.height + 2 * room)
        #expect(vertical.frame.width == bare.frame.width)
        #expect(all.frame.height == vertical.frame.height)
        #expect(all.frame.width == bare.frame.width + 2 * room)
    }
}
