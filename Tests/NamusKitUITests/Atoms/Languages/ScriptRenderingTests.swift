import CoreText
import SwiftUI
import Testing
@testable import NamusKitUI

/// The atoms that hold words or numbers, drawn in Hindi, Tamil and Telugu, and with the digits those languages write
/// in, at the default text size and the largest: what they draw stays inside their frame, numbers are drawn in the
/// script's own digits, and words and numbers aren't cut short or drawn over the view's other parts. Before, no test
/// drew a word of these scripts, and the largest text size was only checked to draw something.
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
    /// The locale whose digits the native-digit drawings are compared with.
    nonisolated static let latinDigits = Locale(identifier: "en_IN")
    /// A narrow space for a chip's or a badge's words, in points: less than a several-word title needs on one line.
    static let labelWidth: CGFloat = 160
    /// A narrow phone's width less its margins, in points: where the atoms' and molecules' script tests draw a view
    /// that holds a title.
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

    @Test("An avatar's initials stay inside its circle, whole", arguments: ScriptSample.all, textSizes)
    func avatarInitials(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let initials = AvatarLook.initials(from: sample.name)
        #expect(!initials.isEmpty, "the name has initials to draw")
        let textScale: CGFloat = textSize.isAccessibilitySize ? 2 : 1
        for size in [Avatar.Size.small, .medium, .extraLarge] {
            let drawn = try ScriptDrawing.draw(Avatar(sample.name, size: size), textSize: textSize)
            #expect(drawn.pixels.isVisible(inside: drawn.frame))
            #expect(!drawn.overflows, "\(size)")
            let diameter = size.diameter(density: .regular, textScale: textScale)
            func mark(_ text: String) throws -> ScriptDrawing.Drawn {
                let mark = AvatarMark(initials: text, systemImage: nil, diameter: diameter)
                return try ScriptDrawing.draw(mark.frame(width: diameter, height: diameter), textSize: textSize)
            }
            #expect(ScriptDrawing.differ(try mark(initials), try mark(initials + "W")), "cut short in \(size)")
        }
    }

    @Test(
        "A step marker's number is drawn in the script's own digits, whole and inside the marker",
        arguments: ScriptSample.all, textSizes
    )
    func stepMarkerNumbers(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        #expect(7.formatted(.number.locale(sample.nativeDigits)) == sample.seven, "the locale writes its own digits")
        func drawn(_ number: Int, locale: Locale) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(StepMarker(status: .current, number: number), textSize: textSize, locale: locale)
        }
        for number in [7, 12, 99] {
            let native = try drawn(number, locale: sample.nativeDigits)
            #expect(!native.overflows, "\(number)")
            // One digit more after the number: alike only if the number already ended in an ellipsis.
            let longer = try drawn(number * 10 + 1, locale: sample.nativeDigits)
            #expect(ScriptDrawing.differ(native, longer), "\(number) is cut short")
            let latin = try drawn(number, locale: Self.latinDigits)
            #expect(ScriptDrawing.differ(native, latin), "\(number) is drawn in the script's digits")
        }
    }

    @Test(
        "A badge's count is drawn in the script's own digits, and it and its words stay inside it",
        arguments: ScriptSample.all, textSizes
    )
    func badges(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let badges: [(String, Badge)] = [
            ("count", Badge(count: 7)),
            ("overflow", Badge(count: 1_000)),
            ("label", Badge(Text(verbatim: sample.label)))
        ]
        for (name, badge) in badges {
            let drawn = try ScriptDrawing.draw(badge, textSize: textSize, locale: sample.nativeDigits)
            #expect(drawn.pixels.isVisible(inside: drawn.frame), "\(name)")
            #expect(!drawn.overflows, "\(name)")
        }
        for (name, badge) in badges.prefix(2) {
            let native = try ScriptDrawing.draw(badge, textSize: textSize, locale: sample.nativeDigits)
            let latin = try ScriptDrawing.draw(badge, textSize: textSize, locale: Self.latinDigits)
            #expect(ScriptDrawing.differ(native, latin), "\(name) is drawn in the script's digits")
        }
    }

    /// A badge's words take one line at the default sizes, so labels line up; at accessibility sizes they take as
    /// many lines as they need.
    @Test(
        "A badge's words show whole at its own width, and at accessibility sizes wrap in a narrow space, over its fill",
        arguments: ScriptSample.all, textSizes
    )
    func badgeTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try Self.checkTitle(sample.label, textSize: textSize) { Badge($0) }
        if textSize.isAccessibilitySize {
            try Self.checkTitle(sample.title, textSize: textSize, width: Self.labelWidth) { Badge($0) }
        }
    }

    /// A chip's title takes one line at the default sizes, so chips line up; at accessibility sizes it takes as many
    /// lines as it needs.
    @Test(
        "A chip's title shows whole at its own width, and at accessibility sizes wraps in a narrow space, on the chip",
        arguments: ScriptSample.all, textSizes
    )
    func chipTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = textSize.isAccessibilitySize ? Self.labelWidth : nil
        let title = textSize.isAccessibilitySize ? sample.title : sample.label
        try Self.checkTitle(title, textSize: textSize, width: width) { Chip($0, systemImage: "bell") }
        try Self.checkTitle(title, textSize: textSize, width: width) { Chip($0, isSelected: true) }
    }

    @Test(
        "A code's box is as wide as the script's widest digit, which stays inside it",
        arguments: ScriptSample.all, textSizes
    )
    func codeBoxes(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let digits = (0...9).map { $0.formatted(.number.locale(sample.nativeDigits)) }
        let latin = try ScriptDrawing.draw(CodeCharacterBox(character: "0", alphabet: .digits), textSize: textSize)
        for digit in digits {
            let character = try #require(digit.first)
            let box = CodeCharacterBox(character: character, alphabet: .digits)
            let drawn = try ScriptDrawing.draw(box, textSize: textSize)
            #expect(!drawn.overflows, "\(digit)")
            #expect(drawn.pixels.width == latin.pixels.width, "every box of a code is one width: \(digit)")
        }
    }

    /// Draws the view `make` builds around `title` at its ideal width and checks nothing is drawn outside the view and
    /// the title, drawn there, falls only on the view's background; then, given a `width`, draws it that narrow and
    /// checks the same, and that it holds as much of the title, wrapped rather than cut short.
    ///
    /// A wrapped title draws the same glyphs as the one-line title, so the narrow drawing must hold all but the
    /// anti-aliasing of the ideal one's title pixels; a title that lost its last word to an ellipsis falls short.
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
        #expect(!shownIdeal.overflows, "drawn outside the view at its ideal width")
        let ideal = ScriptDrawing.titlePixels(shown: shownIdeal, hidden: try drawn(hidden, width: nil))
        #expect(ideal.count > 0, "the title draws")
        #expect(ideal.overlapping <= ScriptDrawing.noticeableDifference, "the title draws over the view's other parts")
        guard let width else { return }
        let shownNarrow = try drawn(shown, width: width)
        #expect(!shownNarrow.overflows, "drawn outside the view at \(width) points")
        let narrow = ScriptDrawing.titlePixels(shown: shownNarrow, hidden: try drawn(hidden, width: width))
        #expect(Double(narrow.count) >= Double(ideal.count) * 0.97, "the title is cut short at \(width) points")
        #expect(narrow.overlapping <= ScriptDrawing.noticeableDifference, "the title draws over the view's other parts")
    }
}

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
