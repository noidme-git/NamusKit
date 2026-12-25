import CoreText
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
#if os(macOS)
import AppKit
#endif

/// The checks the script tests share, and the text sizes and widths they draw at. Those tests draw the views that hold
/// words or numbers in Hindi, Tamil and Telugu, and with the digits those languages write in, at the default text size
/// and the largest: what they draw stays inside their frame, numbers are drawn in the script's own digits, and words
/// and numbers aren't cut short or drawn over the view's other parts. Before, no test drew a word of these scripts, and
/// the largest text size was only checked to draw something. Each view's script tests sit at its level, beside its
/// other tests or in ``ScriptRenderingMoleculeTests`` and ``ScriptRenderingOrganismTests``.
///
/// A view that cuts text short ends it in an ellipsis where it runs out of room, so it draws the text, and the same
/// text with more after it, alike: that's how these tests find text cut short inside a fixed frame. Where a view grows
/// with its words, its title is drawn at its ideal width and in a narrow space, and the narrow drawing must hold as
/// much of the title as the ideal one.
///
/// On the Mac text draws at one size whatever the text size, so there the largest size checks the branches that read
/// it (stacking, line limits); on iOS it checks text that has grown, too.
@MainActor
struct ScriptRenderingTests {
    nonisolated static let textSizes: [DynamicTypeSize] = [.large, .accessibility5]
    /// A narrow space for a chip's or a badge's words, in points: less than a several-word title needs on one line.
    static let labelWidth: CGFloat = 160
    /// A narrow phone's width less its margins, in points: where the components' script tests draw a view that holds a
    /// title.
    static let narrowWidth: CGFloat = 288

    @Test("The cut-short check finds text that ends in an ellipsis, and passes text drawn whole")
    func cutShortCheck() throws {
        func drawn(_ text: String, width: CGFloat) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(
                Text(verbatim: text).lineLimit(1).frame(width: width, alignment: .leading),
                textSize: .large
            )
        }
        let title = ScriptSample.hindi.title
        #expect(!ScriptDrawing.differ(try drawn(title, width: 40), try drawn(title + "W", width: 40)))
        let digit = ScriptSample.hindi.seven
        #expect(ScriptDrawing.differ(try drawn(digit, width: 40), try drawn(digit + "W", width: 40)))
    }

    /// Counted by the pixels it touched, a title wrapped under a narrow bar on iOS came out short of the same title on
    /// fewer lines by up to seven in a hundred: each line's glyphs fall across the pixels differently, and a stroke
    /// across two pixels touches twice as many as one on a single pixel.
    @Test("A title's ink is how much it draws, the same wherever its strokes fall across the pixels")
    func inkIsAnAmount() throws {
        let hidden = try Self.strokes([])
        let onOne = ScriptDrawing.titlePixels(shown: try Self.strokes([(2, 255)]), hidden: hidden)
        let acrossTwo = ScriptDrawing.titlePixels(shown: try Self.strokes([(2, 128), (3, 127)]), hidden: hidden)
        #expect(onOne.count == 4 && acrossTwo.count == 8, "a stroke four pixels tall, on one column or two")
        #expect(ScriptDrawing.keepsInk(onOne.ink, of: acrossTwo.ink))
        #expect(ScriptDrawing.keepsInk(acrossTwo.ink, of: onOne.ink))
    }

    /// A drawing six pixels wide and four tall, its frame the whole of it, with a black stroke down each of `columns`
    /// at its opacity.
    private static func strokes(_ columns: [(column: Int, alpha: UInt8)]) throws -> ScriptDrawing.Drawn {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil,
            width: 6,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for (column, alpha) in columns {
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: CGFloat(alpha) / 255))
            context.fill(CGRect(x: column, y: 0, width: 1, height: 4))
        }
        let pixels = try #require(context.makeImage().flatMap { Pixels($0) })
        return ScriptDrawing.Drawn(pixels: pixels, frame: PixelFrame(left: 0, top: 0, width: 6, height: 4))
    }

    /// The background was the colour most of the view is: under a short word, a symbol's shape larger than the empty
    /// space around the word was taken for it, and the whole word counted as drawn over the shape.
    @Test("The overlap check reads the background under the title, and finds a part the title draws over")
    func overlapCheck() throws {
        func overlapping(_ make: (Text) -> some View) throws -> Int {
            let title = ScriptSample.hindi.label
            let shown = try ScriptDrawing.draw(make(Text(verbatim: title)), textSize: .large)
            let clear = Text(verbatim: title).foregroundStyle(Color.clear)
            let hidden = try ScriptDrawing.draw(make(clear), textSize: .large)
            let pixels = ScriptDrawing.titlePixels(shown: shown, hidden: hidden)
            #expect(pixels.count > 0, "the title draws")
            return pixels.overlapping
        }
        // A large shape above a short word, as an action tile's symbol is: the word is on the empty space below it.
        #expect(try overlapping { title in
            VStack(spacing: 4) {
                Circle().fill(Color.white).frame(width: 120, height: 120)
                title.font(.caption)
            }
        } <= ScriptDrawing.noticeableDifference)
        // A word drawn across a mark beside it.
        #expect(try overlapping { title in
            title.font(.caption)
                .background(alignment: .leading) { Rectangle().fill(Color.blue).frame(width: 20) }
        } > ScriptDrawing.noticeableDifference)
    }

    /// A check that compares two drawings made at different times counted a moment's difference as the view's own: in a
    /// fresh process the search field draws its prompt lighter for a few milliseconds, so a title drawn then, and
    /// hidden later, counted the prompt as drawn over by the title. Each case: the greys a drawing step draws in turn,
    /// the last one from then on; and how many drawings it takes to see two in a row alike. That `draw` itself goes
    /// through this rule is ``drawSettles()``'s check.
    @Test(
        "The settle rule draws until two drawings in a row match, and gives back the second of them",
        arguments: [([120], 2), ([200, 120], 3), ([210, 180, 150, 120], 5)] as [([UInt8], Int)]
    )
    func settles(greys: [UInt8], draws: Int) throws {
        var sequence = GreySequence(greys)
        let drawn = try ScriptDrawing.settled { try sequence.next() }
        #expect(sequence.draws == draws)
        #expect(GreySequence.grey(of: drawn) == greys.last)
    }

    @Test("A view that never draws alike twice in a row is drawn five times, and fails naming its last two drawings")
    func neverSettles() throws {
        var sequence = GreySequence([250, 200, 150, 100, 50, 0])
        let failure = try #require(throws: ScriptDrawing.Unsettled.self) {
            try ScriptDrawing.settled { try sequence.next() }
        }
        #expect(sequence.draws == 5)
        #expect(GreySequence.grey(of: failure.previous) == 100)
        #expect(GreySequence.grey(of: failure.last) == 50)
        #expect(failure.description == """
            drawn 5 times, no two drawings in a row alike: drawings 4 and 5 differ in 4 pixels, within columns 0-1 \
            and rows 0-1
            """)
    }

    #if os(macOS)
    /// Every script check reads what `draw` gives back, so `draw` must host the view through the settle rule, not
    /// once. A view that draws black the first time AppKit hosts it and white from then on is hosted three times
    /// (black, white, white) and read white; hosted once, it would be read black. iOS draws through `ImageRenderer`,
    /// which doesn't host platform views, so this runs on the Mac.
    @Test("The script checks' drawing hosts a view again until two drawings in a row match, and reads the last")
    func drawSettles() throws {
        let hostings = HostingCount()
        let drawn = try ScriptDrawing.draw(
            BlackOnFirstHosting(hostings: hostings).frame(width: 20, height: 20),
            textSize: .large
        )
        #expect(hostings.count == 3)
        let centre = drawn.pixels.colour(column: drawn.pixels.width / 2, row: drawn.pixels.height / 2)
        #expect(centre.colour.isClose(to: SRGBColor(red: 255, green: 255, blue: 255)), "read as it draws once settled")
    }
    #endif

    /// Draws the view `make` builds around `title` at its ideal width and checks nothing is drawn outside the view and
    /// the title, drawn there, falls only on the view's background; then, given a `width`, draws it that narrow and
    /// checks the same, and that it holds as much of the title, wrapped rather than cut short.
    ///
    /// A wrapped title draws the same glyphs as the one-line title, so the narrow drawing must hold all but the
    /// anti-aliasing of the ideal one's title ink (``ScriptDrawing/keepsInk(_:of:)``); a title that lost its last
    /// word to an ellipsis falls short.
    static func checkTitle(
        _ title: String,
        textSize: DynamicTypeSize,
        width: CGFloat? = nil,
        make: (Text) -> some View
    ) throws {
        func drawn(_ text: Text, width: CGFloat?) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(make(text), textSize: textSize, width: width)
        }
        let shown = Text(verbatim: title)
        let hidden = Text(verbatim: title).foregroundStyle(Color.clear)
        let shownIdeal = try drawn(shown, width: nil)
        #expect(!shownIdeal.overflows, "drawn outside the view at its ideal width: \(shownIdeal.reach)")
        let ideal = ScriptDrawing.titlePixels(shown: shownIdeal, hidden: try drawn(hidden, width: nil))
        #expect(ideal.count > 0, "the title draws")
        #expect(ideal.overlapping <= ScriptDrawing.noticeableDifference, "the title draws over the view's other parts")
        guard let width else { return }
        let shownNarrow = try drawn(shown, width: width)
        #expect(!shownNarrow.overflows, "drawn outside the view at \(width) points: \(shownNarrow.reach)")
        let narrow = ScriptDrawing.titlePixels(shown: shownNarrow, hidden: try drawn(hidden, width: width))
        #expect(ScriptDrawing.keepsInk(narrow.ink, of: ideal.ink), "the title is cut short at \(width) points")
        #expect(narrow.overlapping <= ScriptDrawing.noticeableDifference, "the title draws over the view's other parts")
    }
}

/// A drawing step for ``ScriptDrawing/settled(_:)``'s tests: it draws a sequence of greys in turn, each as a drawing
/// two pixels square, and the last one again once the sequence runs out, as a view that settles late, or never, draws.
private struct GreySequence {
    private let greys: [UInt8]
    /// How many drawings it has made.
    private(set) var draws = 0

    init(_ greys: [UInt8]) {
        self.greys = greys
    }

    /// The sequence's next drawing.
    mutating func next() throws -> ScriptDrawing.Drawn {
        let grey = CGFloat(greys[min(draws, greys.count - 1)]) / 255
        draws += 1
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil,
            width: 2,
            height: 2,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        let image = try #require(context.makeImage())
        let pixels = try #require(Pixels(image))
        return ScriptDrawing.Drawn(pixels: pixels, frame: PixelFrame(left: 0, top: 0, width: 2, height: 2))
    }

    /// The grey one of the sequence's drawings is.
    static func grey(of drawn: ScriptDrawing.Drawn) -> UInt8 {
        drawn.pixels.colour(column: 0, row: 0).colour.red
    }
}

#if os(macOS)
/// How many times AppKit has hosted a ``BlackOnFirstHosting``: each hosting view makes the platform view anew.
@MainActor
private final class HostingCount {
    var count = 0
}

/// A platform view that fills black the first time it's hosted and white every time after: a view that draws
/// differently for a moment after its first hosting, as the search field's prompt does in a fresh process.
private struct BlackOnFirstHosting: NSViewRepresentable {
    let hostings: HostingCount

    func makeNSView(context: Context) -> Filled {
        hostings.count += 1
        return Filled(colour: hostings.count == 1 ? .black : .white)
    }

    func updateNSView(_ view: Filled, context: Context) {}

    /// A view filled with one colour.
    final class Filled: NSView {
        private let colour: NSColor

        init(colour: NSColor) {
            self.colour = colour
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) {
            return nil
        }

        override func draw(_ dirtyRect: NSRect) {
            colour.setFill()
            bounds.fill()
        }
    }
}
#endif

/// A brand's font family needn't hold Devanagari, Tamil or Telugu: where it has no glyph for a character, the system
/// draws that character in its own font for the script, at the same size. This proves the system has one for each,
/// from a family that has none.
@MainActor
struct BrandFontFallbackTests {
    /// A family every Apple system has, with Latin letters and no Indic ones.
    static let latinFamily = "Georgia"

    @Test("A Latin-only brand family falls back to a system font that covers each script", arguments: ScriptSample.all)
    func fallback(sample: ScriptSample) throws {
        let size = Typography.pointSize(of: .body)
        let brand = CTFontCreateWithName(Self.latinFamily as CFString, size, nil)
        let characters = sample.title.filter { !$0.isWhitespace }
        let text = String(characters) as CFString
        let range = CFRange(location: 0, length: CFStringGetLength(text))
        let brandCovers = CTFontCopyCharacterSet(brand) as CharacterSet
        #expect(!String(characters).unicodeScalars.allSatisfy(brandCovers.contains), "the family has no such glyphs")
        let fallback = CTFontCreateForString(brand, text, range)
        let fallbackCovers = CTFontCopyCharacterSet(fallback) as CharacterSet
        let joiners: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]
        let drawnScalars = String(characters).unicodeScalars.filter { !joiners.contains($0) }
        #expect(drawnScalars.allSatisfy(fallbackCovers.contains), "the system's font for the script covers it")
        #expect(abs(CTFontGetSize(fallback) - size) < 0.5, "at the brand's size")
    }

    /// A bare text, so its ink is held only to the overhang any text has past its typographic frame.
    @Test("Words in each script draw in a brand's Latin-only family", arguments: ScriptSample.all)
    func draws(sample: ScriptSample) throws {
        let typography = Typography(fontFamily: Self.latinFamily)
        let view = Text(verbatim: sample.label).font(typography.font(.body))
        let drawn = try ScriptDrawing.draw(view, textSize: .large)
        #expect(drawn.pixels.isVisible(inside: drawn.frame))
        #expect(!drawn.overhangs)
    }
}
