import CoreText
import SwiftUI
import Testing
@testable import NamusKitUI

/// The atoms that hold words or numbers, drawn in Hindi, Tamil and Telugu, and with the digits those languages write
/// in, at the default text size and the largest: what they draw stays inside their frame, and a title isn't cut short
/// or drawn over the view's other parts. Before, no test drew a word of these scripts, and the largest text size was
/// only checked to draw something.
///
/// On the Mac text draws at one size whatever the text size, so there the largest size checks the branches that read
/// it (stacking, line limits); on iOS it checks text that has grown, too.
@MainActor
struct ScriptRenderingTests {
    nonisolated static let textSizes: [DynamicTypeSize] = [.large, .accessibility5]

    @Test("An avatar's initials stay inside its circle", arguments: ScriptSample.all, textSizes)
    func avatarInitials(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        #expect(!AvatarLook.initials(from: sample.name).isEmpty, "the name has initials to draw")
        for size in [Avatar.Size.small, .medium, .extraLarge] {
            let drawn = try ScriptDrawing.draw(Avatar(sample.name, size: size), textSize: textSize)
            #expect(drawn.pixels.isVisible(inside: drawn.frame))
            #expect(!drawn.overflows, "\(size)")
        }
    }

    @Test(
        "A step marker's number, in the script's own digits, stays inside the marker",
        arguments: ScriptSample.all, textSizes
    )
    func stepMarkerNumbers(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        #expect(7.formatted(.number.locale(sample.nativeDigits)) == sample.seven, "the locale writes its own digits")
        for number in [7, 12, 99] {
            let marker = StepMarker(status: .current, number: number)
            let drawn = try ScriptDrawing.draw(marker, textSize: textSize, locale: sample.nativeDigits)
            #expect(!drawn.overflows, "\(number)")
        }
    }

    @Test(
        "A badge's count, in the script's own digits, and its words stay inside it",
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
    }

    @Test(
        "A badge's words are never cut short, and draw over nothing but its fill",
        arguments: ScriptSample.all, textSizes
    )
    func badgeTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try Self.checkTitle(sample.label, textSize: textSize) { Badge($0) }
    }

    @Test(
        "A chip's title is never cut short, and draws over nothing but the chip",
        arguments: ScriptSample.all, textSizes
    )
    func chipTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try Self.checkTitle(sample.label, textSize: textSize) { Chip($0, systemImage: "bell") }
        try Self.checkTitle(sample.label, textSize: textSize) { Chip($0, isSelected: true) }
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
            #expect(CodeAlphabet.digits.sizingCharacters.contains(character), "\(digit) sizes the boxes")
            let box = CodeCharacterBox(character: character, alphabet: .digits)
            let drawn = try ScriptDrawing.draw(box, textSize: textSize)
            #expect(!drawn.overflows, "\(digit)")
            #expect(drawn.pixels.width == latin.pixels.width, "every box of a code is one width: \(digit)")
        }
    }

    /// Draws the view `make` builds around `title` at its ideal width and checks the title, drawn there, shows whole
    /// and falls only on the view's background, and at a narrow width shows as much: wrapped, never cut short.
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
        let ideal = ScriptDrawing.titlePixels(
            shown: try drawn(shown, width: nil),
            hidden: try drawn(hidden, width: nil)
        )
        #expect(ideal.count > 0, "the title draws")
        #expect(ideal.overlapping <= ideal.count / 100, "the title draws over the view's other parts")
        guard let width else { return }
        let shownNarrow = try drawn(shown, width: width)
        #expect(!shownNarrow.overflows)
        let narrow = ScriptDrawing.titlePixels(shown: shownNarrow, hidden: try drawn(hidden, width: width))
        #expect(Double(narrow.count) >= Double(ideal.count) * 0.85, "the title is cut short at \(width) points")
        #expect(narrow.overlapping <= narrow.count / 100, "the title draws over the view's other parts")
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

    @Test("Words in each script draw in a brand's Latin-only family", arguments: ScriptSample.all)
    func draws(sample: ScriptSample) throws {
        let typography = Typography(fontFamily: Self.latinFamily)
        let view = Text(verbatim: sample.label).font(typography.font(.body))
        let drawn = try ScriptDrawing.draw(view, textSize: .large)
        #expect(drawn.pixels.isVisible(inside: drawn.frame))
        #expect(!drawn.overflows)
    }
}
