import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Words in the scripts of the languages the kit ships besides English, and the locales that write numbers in their
/// own digits: what the rendering tests draw the kit's views with.
///
/// Devanagari, Tamil and Telugu stack vowel signs above and below the line, further than Latin does, and their words
/// run longer, so a view that fits English can clip, cut short or overlap them.
struct ScriptSample: CustomTestStringConvertible, Sendable {
    /// The language, as its catalogue names it.
    let language: String
    /// A person's name, for an avatar's initials.
    let name: String
    /// A short label, as a chip or a badge holds.
    let label: String
    /// A title several words long, as a row or a banner holds.
    let title: String
    /// The locale that writes numbers in the script's own digits.
    let nativeDigits: Locale
    /// The script's digit seven, as `nativeDigits` writes 7.
    let seven: String

    /// The sample's language with Latin digits: what ``nativeDigits`` writes, but for the digits, so a view drawn in
    /// each differs only where it writes a number as the locale does.
    var latinDigits: Locale {
        Locale(identifier: "\(language)_IN@numbers=latn")
    }

    var testDescription: String { language }

    /// Hindi, in Devanagari.
    static let hindi = ScriptSample(
        language: "hi",
        name: "अनुश्री क्षीरसागर",
        label: "प्रतिक्रियाएँ",
        title: "आपकी सूचनाएँ और प्रतिक्रियाएँ यहाँ दिखेंगी",
        nativeDigits: Locale(identifier: "hi_IN@numbers=deva"),
        seven: "७"
    )

    /// Tamil.
    static let tamil = ScriptSample(
        language: "ta",
        name: "செல்வி கிருஷ்ணமூர்த்தி",
        label: "அறிவிப்புகள்",
        title: "உங்கள் அறிவிப்புகளும் பதில்களும் இங்கே தோன்றும்",
        nativeDigits: Locale(identifier: "ta_IN@numbers=tamldec"),
        seven: "௭"
    )

    /// Telugu.
    static let telugu = ScriptSample(
        language: "te",
        name: "శ్రీనివాస్ వెంకటేశ్వర్లు",
        label: "ప్రతిస్పందనలు",
        title: "మీ నోటిఫికేషన్\u{200C}లు మరియు ప్రతిస్పందనలు ఇక్కడ కనిపిస్తాయి",
        nativeDigits: Locale(identifier: "te_IN@numbers=telu"),
        seven: "౭"
    )

    /// The three.
    static let all = [hindi, tamil, telugu]
}

/// Draws a view with empty space around it, to find where what it draws falls against its own frame.
@MainActor
enum ScriptDrawing {
    /// The empty space drawn around a view, in points: wider than any overflow the tests look for.
    nonisolated static let margin = 24
    /// The pixels to a point the tests draw at.
    nonisolated static let scale = 2
    /// How far, in points, a bare text's ink may pass its frame: a text's frame is its lines' typographic box, and the
    /// marks Devanagari, Tamil and Telugu draw above and below the line, and a fallback font's side bearings, reach a
    /// little past it: Telugu's marks below the line, in the system's fallback for a Latin-only brand family, by about
    /// two and a half points. A kit view that holds text keeps room for them, and is held to its frame.
    nonisolated static let textOverhang = 3

    /// A view drawn in a theme and setting, with its frame in the drawing's pixels. A failed check prints it by its
    /// size, its frame, and how far it draws past each side of the frame.
    struct Drawn: CustomStringConvertible {
        let pixels: Pixels
        /// The view's own frame: the drawing less the margin around it.
        let frame: PixelFrame

        /// The view's frame, a point larger on every side: the most that anti-aliasing and rounding a size to whole
        /// points reach past it.
        var frameWithTolerance: PixelFrame {
            PixelFrame(
                left: frame.left - ScriptDrawing.scale,
                top: frame.top - ScriptDrawing.scale,
                width: frame.width + 2 * ScriptDrawing.scale,
                height: frame.height + 2 * ScriptDrawing.scale
            )
        }

        /// Whether anything is drawn outside the view's frame.
        var overflows: Bool {
            pixels.isVisible(outside: frameWithTolerance)
        }

        /// How far past each side of its frame, beyond the tolerance, the view draws: where ``overflows`` finds it.
        var reach: PixelReach {
            pixels.reach(past: frameWithTolerance)
        }

        var description: String {
            "\(pixels), the view \(frame.width) by \(frame.height) at \(frame.left), \(frame.top): \(reach)"
        }

        /// Whether a bare text's ink passes its frame by more than ``ScriptDrawing/textOverhang``.
        var overhangs: Bool {
            let allowance = ScriptDrawing.textOverhang * ScriptDrawing.scale
            let frame = PixelFrame(
                left: frame.left - allowance,
                top: frame.top - allowance,
                width: frame.width + 2 * allowance,
                height: frame.height + 2 * allowance
            )
            return pixels.isVisible(outside: frame)
        }
    }

    /// `view` in the solid family, light, at `textSize` in `locale`, drawn as Reduce Transparency and Reduce Motion
    /// draw it, and as Differentiate Without Color does where `differentiatesWithoutColor`, `width` points wide or at
    /// its ideal width, with ``margin`` of empty space around it; drawn until it has settled (``settled(_:)``).
    ///
    /// Reduce Motion holds still what moves on its own, such as a placeholder's pulse or a ring that turns while a
    /// video records, which every view in the kit stops where motion is reduced: the checks read where words sit, and
    /// a view that never stops moving would never settle.
    static func draw(
        _ view: some View,
        textSize: DynamicTypeSize,
        locale: Locale = Locale(identifier: "en_IN"),
        width: CGFloat? = nil,
        differentiatesWithoutColor: Bool = false
    ) throws -> Drawn {
        let framed = view
            .frame(width: width)
            .padding(CGFloat(margin))
            .theme(.solid)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.locale, locale)
            .environment(\._accessibilityReduceTransparency, true)
            .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            .forcingAccessibility(.reducesMotion)
        return try settled {
            guard let image = OffscreenDrawing.image(of: framed, scale: scale), let pixels = Pixels(image) else {
                throw DrawingFailed()
            }
            let inset = margin * scale
            let frame = PixelFrame(
                left: inset,
                top: inset,
                width: pixels.width - 2 * inset,
                height: pixels.height - 2 * inset
            )
            return Drawn(pixels: pixels, frame: frame)
        }
    }

    /// The most times ``settled(_:)`` draws a view, looking for two drawings in a row that match.
    nonisolated static let drawingTries = 5

    /// What `drawing` draws once it has settled: it draws until two drawings in a row match pixel for pixel, at most
    /// ``drawingTries`` times, and gives back the second of the two.
    ///
    /// A check that compares two drawings of a view, made at different times, counts any difference between them as
    /// the view's: but a view can draw differently for a moment. In a fresh process the search field draws its prompt
    /// a lighter grey for a few milliseconds after the first one is hosted, longer under load, so a title drawn then
    /// and hidden after counted the prompt as drawn over by the title; and a running time draws the next second once
    /// one turns. Two drawings in a row alike show what the view draws when it's steady. So every view is drawn at
    /// least twice.
    ///
    /// - Throws: ``Unsettled``, naming the last two drawings, when no two in a row match; or what `drawing` throws.
    static func settled(_ drawing: () throws -> Drawn) throws -> Drawn {
        var previous = try drawing()
        var last = try drawing()
        var draws = 2
        while last.pixels != previous.pixels {
            guard draws < drawingTries else { throw Unsettled(previous: previous, last: last) }
            previous = last
            last = try drawing()
            draws += 1
        }
        return last
    }

    /// A view drew differently each of the ``drawingTries`` times it was drawn: no two drawings in a row matched.
    struct Unsettled: Error, CustomStringConvertible {
        /// The drawing before the last.
        let previous: Drawn
        /// The last drawing.
        let last: Drawn

        /// Which drawings they were, and where they differ: their sizes, or how many pixels and the box around them.
        var description: String {
            let tries = ScriptDrawing.drawingTries
            let named = "drawn \(tries) times, no two drawings in a row alike: drawings \(tries - 1) and \(tries)"
            let one = previous.pixels
            let other = last.pixels
            guard one.width == other.width, one.height == other.height else {
                return "\(named) are \(one.width)×\(one.height) and \(other.width)×\(other.height) pixels"
            }
            let differing = (0..<one.height).flatMap { row in
                (0..<one.width).compactMap { column in
                    one.colour(column: column, row: row) != other.colour(column: column, row: row) ? (column, row) : nil
                }
            }
            let columns = differing.map(\.0)
            let rows = differing.map(\.1)
            return "\(named) differ in \(differing.count) pixels, within columns \(columns.min() ?? 0)-"
                + "\(columns.max() ?? 0) and rows \(rows.min() ?? 0)-\(rows.max() ?? 0)"
        }
    }

    /// A drawing came out empty or at no size.
    struct DrawingFailed: Error {}

    /// What a title draws in a view, as ``titlePixels(shown:hidden:)`` reads it.
    struct TitleInk {
        /// The pixels the title draws.
        let count: Int
        /// How many of them fall on something else the view draws, rather than on the background the title sits on.
        let overlapping: Int
        /// How much ink the title is, which ``ScriptDrawing/keepsInk(_:of:)`` compares: how far every pixel of the
        /// view drawn with it is from the one without, channel by channel, opacity applied. The same glyphs come to
        /// the same wherever their strokes fall across the pixels, which the count doesn't: a stroke across two pixels
        /// touches twice as many as one on a single pixel.
        let ink: Int
    }

    /// What a title draws in a view: the pixels where the view drawn with the title (`shown`) differs from the same
    /// view with the title invisible (`hidden`), laid out alike; how many of them fall on something else the view
    /// draws, rather than on the background the title sits on: the colour most of the title's own box is, drawn
    /// without it; and how much ink it is.
    ///
    /// The background is read under the title, not across the whole view: in a tile whose symbol's shape is larger
    /// than the empty space around a short word, the shape is the colour most of the view is, and every pixel of the
    /// word, drawn on the empty space below it, would count as drawn over the shape.
    static func titlePixels(shown: Drawn, hidden: Drawn) -> TitleInk {
        var drawn: [(column: Int, row: Int)] = []
        var ink = 0
        for row in hidden.frame.rows {
            for column in hidden.frame.columns {
                let pixel = shown.pixels.colour(column: column, row: row)
                let without = hidden.pixels.colour(column: column, row: row)
                ink += difference(pixel, without)
                if !isSame(pixel, without) {
                    drawn.append((column, row))
                }
            }
        }
        guard let left = drawn.map(\.column).min(), let right = drawn.map(\.column).max(),
              let top = drawn.map(\.row).min(), let bottom = drawn.map(\.row).max() else {
            return TitleInk(count: 0, overlapping: 0, ink: ink)
        }
        let box = PixelFrame(left: left, top: top, width: right - left + 1, height: bottom - top + 1)
        let background = commonest(in: hidden.pixels, within: box)
        let overlapping = drawn.count { pixel in
            !isSame(hidden.pixels.colour(column: pixel.column, row: pixel.row), background)
        }
        return TitleInk(count: drawn.count, overlapping: overlapping, ink: ink)
    }

    /// How far apart two pixels are: the sum of their channels' differences, each colour channel with its opacity
    /// applied, as it's drawn.
    private static func difference(
        _ one: (colour: SRGBColor, alpha: UInt8),
        _ other: (colour: SRGBColor, alpha: UInt8)
    ) -> Int {
        func channels(_ pixel: (colour: SRGBColor, alpha: UInt8)) -> [Int] {
            let alpha = Int(pixel.alpha)
            let colour = [pixel.colour.red, pixel.colour.green, pixel.colour.blue].map { Int($0) * alpha / 255 }
            return colour + [alpha]
        }
        return zip(channels(one), channels(other)).reduce(0) { $0 + abs($1.0 - $1.1) }
    }

    /// What a mark drawn over a view covers of its text: the text's ink, the pixels where the view drawn with the text
    /// (`shown`) differs from it drawn without (`hidden`); and how many of them the view drawn with the mark too
    /// (`marked`), laid out alike, draws differently.
    static func inkCovered(shown: Drawn, hidden: Drawn, marked: Drawn) -> (count: Int, covered: Int) {
        var count = 0
        var covered = 0
        for row in shown.frame.rows {
            for column in shown.frame.columns {
                let drawn = shown.pixels.colour(column: column, row: row)
                guard !isSame(drawn, hidden.pixels.colour(column: column, row: row)) else { continue }
                count += 1
                if !isSame(drawn, marked.pixels.colour(column: column, row: row)) {
                    covered += 1
                }
            }
        }
        return (count, covered)
    }

    /// The fewest pixels two drawings differ by for one to show something the other doesn't: a point's worth, more
    /// than rounding moves.
    nonisolated static let noticeableDifference = scale * scale

    /// Whether a text drawn in a narrow space, with `narrow` ink, keeps the `ideal` ink it draws at its ideal width:
    /// all of it but the anti-aliasing where its lines break. Wrapped, it draws the same glyphs; cut short to an
    /// ellipsis, it loses some. Ink is an amount, such as a drawing's ``Pixels/ink`` or a title's
    /// (``titlePixels(shown:hidden:)``), never a count of pixels.
    nonisolated static func keepsInk(_ narrow: Int, of ideal: Int) -> Bool {
        Double(narrow) >= Double(ideal) * 0.97
    }

    /// Whether `one` and `other` look different: they're of different sizes, or more than ``noticeableDifference``
    /// of their pixels differ.
    static func differ(_ one: Drawn, _ other: Drawn) -> Bool {
        guard one.pixels.width == other.pixels.width, one.pixels.height == other.pixels.height else { return true }
        var differing = 0
        for row in 0..<one.pixels.height {
            for column in 0..<one.pixels.width
            where !isSame(one.pixels.colour(column: column, row: row), other.pixels.colour(column: column, row: row)) {
                differing += 1
                if differing > noticeableDifference { return true }
            }
        }
        return false
    }

    /// The colour, with its opacity, that most of `frame` in `pixels` is.
    private static func commonest(in pixels: Pixels, within frame: PixelFrame) -> (colour: SRGBColor, alpha: UInt8) {
        var counts: [SRGBColor: [UInt8: Int]] = [:]
        for row in frame.rows {
            for column in frame.columns {
                let pixel = pixels.colour(column: column, row: row)
                counts[pixel.colour, default: [:]][pixel.alpha, default: 0] += 1
            }
        }
        let flat = counts.flatMap { colour, alphas in alphas.map { (colour: colour, alpha: $0.key, count: $0.value) } }
        let commonest = flat.max { $0.count < $1.count }
        return (commonest?.colour ?? SRGBColor(red: 0, green: 0, blue: 0), commonest?.alpha ?? 0)
    }

    /// Whether two pixels look alike: both clear, or of about the same colour and opacity.
    private static func isSame(
        _ one: (colour: SRGBColor, alpha: UInt8),
        _ other: (colour: SRGBColor, alpha: UInt8)
    ) -> Bool {
        if one.alpha == 0 && other.alpha == 0 { return true }
        return abs(Int(one.alpha) - Int(other.alpha)) <= 8 && one.colour.isClose(to: other.colour, tolerance: 8)
    }
}
