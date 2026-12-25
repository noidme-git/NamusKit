import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The room a view keeps where its words meet its edges, so the marks Devanagari, Tamil and Telugu draw past a line's
/// box stay inside the view.
@MainActor
struct TextMarkRoomTests {
    /// Grown in proportion, from the smallest spacing, the room fell further short of the marks as the text grew: a
    /// Telugu vowel sign under a badge's footnote drew past it at the largest size.
    @Test("The room is the theme's smallest spacing, grown by as much as the marks grow", arguments: [
        (1, 2), (0.8, 2), (1.5, 3), (2, 5), (3.1, 7), (3.4, 8), (.nan, 2)
    ] as [(CGFloat, CGFloat)])
    func room(textScale: CGFloat, room: CGFloat) {
        #expect(TextMarkRoom.room(spacing: .standard, textScale: textScale) == room)
    }

    @Test("At a side it isn't given, it keeps what the room has grown by past the default size", arguments: [
        (1, 0), (0.8, 0), (1.5, 1), (2, 3), (3.1, 5)
    ] as [(CGFloat, CGFloat)])
    func grownBy(textScale: CGFloat, growth: CGFloat) {
        #expect(TextMarkRoom.grownBy(spacing: .standard, textScale: textScale) == growth)
    }

    /// A Telugu name's marks below its last line met those over the line under it, two points apart, at the largest
    /// text size.
    @Test("Lines of words one under another keep their spacing at the default size, and twice the room's growth more")
    func stackSpacing() {
        #expect(TextMarkStack<EmptyView>.spacing(2, in: .standard, textScale: 1) == 2)
        #expect(TextMarkStack<EmptyView>.spacing(2, in: .standard, textScale: 0.8) == 2)
        #expect(TextMarkStack<EmptyView>.spacing(2, in: .standard, textScale: 2) == 8)
        #expect(TextMarkStack<EmptyView>.spacing(2, in: .standard, textScale: 3.1) == 12)
    }

    /// A badge's footnote words grow faster than body text at the accessibility sizes, and their Telugu marks passed
    /// room that grew as body text does.
    @Test(
        "Room for words in a smaller style grows as that style does, past body text's at the largest size",
        .enabled("Only where text grows with the text size, as on iOS") {
            await OffscreenDrawing.textGrowsWithTextSize
        }
    )
    func roomRelativeToTheWordsStyle() throws {
        func height(_ textStyle: Font.TextStyle) throws -> Int {
            let words = Text(verbatim: "Aa").font(.footnote).textMarkRoom(relativeTo: textStyle)
            let image = OffscreenDrawing.image(of: words.theme(.solid).dynamicTypeSize(.accessibility5), scale: 1)
            return try #require(image).height
        }
        #expect(try height(.footnote) > height(.body))
    }

    /// A notice's padding held its words' marks at the default size; at the largest, Telugu's under the line drew
    /// past its fill.
    @Test("Padding of a view's own is at least the room, which outgrows it at the largest sizes")
    func padding() {
        func length(_ own: CGFloat, at textScale: CGFloat) -> CGFloat {
            TextMarkPadding.length(own, spacing: .standard, textScale: textScale)
        }
        #expect(length(4, at: 1) == 4)
        #expect(length(4, at: 3.1) == 7)
        #expect(length(8, at: 3.1) == 8)
        #expect(length(0, at: 1) == 2)
        #expect(length(0, at: 0.8) == 2)
    }

    /// A regular weight's side bearings stay inside a text's frame at the default size and pass it as the text grows:
    /// at the largest size a Hindi title's last vowel sign reached past the end of a view that kept room above and
    /// below, and the one before a line's first letter past its start.
    @Test(
        "Words in a regular weight that meet the sides stay inside with room above and below, at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func keepsSideBearingsInside(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let title = Text(verbatim: sample.title)
            .textRole(.body)
            .fixedSize(horizontal: false, vertical: true)
            .textMarkRoom(.vertical)
        let ideal = try ScriptDrawing.draw(title, textSize: textSize)
        #expect(!ideal.overflows, "drawn outside the view at its ideal width: \(ideal.reach)")
        let narrow = try ScriptDrawing.draw(title, textSize: textSize, width: ScriptRenderingTests.narrowWidth)
        #expect(!narrow.overflows, "drawn outside the view on a narrow phone: \(narrow.reach)")
    }

    @Test("A denser theme's smaller spacing makes the room smaller, never none")
    func density() {
        let compact = Theme.Density.compact.spacing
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
        #if os(macOS)
        // iOS gives a line of Devanagari at the default size a box that holds its marks; the Mac doesn't.
        let bare = try ScriptDrawing.draw(title(), textSize: .large, width: 288)
        #expect(bare.overflows, "the marks pass a bare title's frame")
        #endif
        let roomy = try ScriptDrawing.draw(title().textMarkRoom(), textSize: .large, width: 288)
        #expect(!roomy.overflows, "drawn outside its frame: \(roomy.reach)")
    }

    @Test(
        "A label in each script stays inside a narrow view with the room, at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func keepsMarksInsideAtEverySize(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let label = Text(verbatim: sample.title).textRole(.label)
        let width = ScriptRenderingTests.narrowWidth
        #if os(macOS)
        // iOS gives a line of Devanagari at the default size a box that holds its marks; the Mac doesn't.
        let bare = try ScriptDrawing.draw(label, textSize: textSize, width: width)
        #expect(bare.overflows, "the script's marks reach past a text's lines")
        #endif
        let roomy = try ScriptDrawing.draw(label.textMarkRoom(), textSize: textSize, width: width)
        #expect(roomy.pixels.isVisible(inside: roomy.frame))
        #expect(!roomy.overflows, "drawn outside its frame: \(roomy.reach)")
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
        #if os(macOS)
        // iOS spaces lines of Telugu at the default size far enough apart that their marks don't meet; the Mac doesn't.
        if sample.language == ScriptSample.telugu.language {
            #expect(try overlap(spaced: false) > ScriptDrawing.noticeableDifference, "the lines' marks meet")
        }
        #endif
        #expect(try overlap(spaced: true) <= ScriptDrawing.noticeableDifference)
    }

    @Test("At the default size it keeps room only on the edges it's given")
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
