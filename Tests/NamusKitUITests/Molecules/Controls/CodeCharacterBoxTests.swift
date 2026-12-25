import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct CodeCharacterBoxTests {
    @Test("A box shows its character whatever its focus, a caret where it's empty and focused, and else nothing")
    func content() {
        #expect(CodeCharacterBoxLook.content(character: "4", isFocused: false) == .character("4"))
        #expect(CodeCharacterBoxLook.content(character: "4", isFocused: true) == .character("4"))
        #expect(CodeCharacterBoxLook.content(character: nil, isFocused: true) == .caret)
        #expect(CodeCharacterBoxLook.content(character: nil, isFocused: false) == .empty)
    }

    /// A box sized by "0" let a "W" of an alphanumeric code spill out of it, and was never tried with the digits of
    /// the kit's other languages.
    @Test("Every box of a code is sized by one widest digit of each script, and a capital W for letters")
    func sizing() {
        #expect(CodeAlphabet.digits.sizingCharacters == CodeAlphabet.widestDigits)
        #expect(CodeAlphabet.widestDigits.count == Self.scriptDigits.count)
        #expect(CodeAlphabet.alphanumeric.sizingCharacters == ["W"] + CodeAlphabet.widestDigits)
    }

    /// The digits 0 to 9 of each script the kit's languages write numbers in: Latin, Devanagari, Tamil and Telugu.
    static let scriptDigits = ["0123456789", "०१२३४५६७८९", "௦௧௨௩௪௫௬௭௮௯", "౦౧౨౩౪౫౬౭౮౯"].map(Array.init)

    /// A box laid out all forty digits on every redraw, to find a width that never changes; it lays out one of each
    /// script now, which must be as wide as the widest of its script, at the default text size and the largest.
    @Test(
        "The digit that sizes a box is the widest of its script, measured in the box's type",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    @MainActor
    func widestDigits(textSize: DynamicTypeSize) throws {
        func width(_ character: Character) throws -> Int {
            let text = Text(verbatim: String(character))
                .textLook(CodeCharacterBoxLook.characterLook)
                .fixedSize()
                .theme(.solid)
                .environment(\.dynamicTypeSize, textSize)
            let image = try #require(OffscreenDrawing.image(of: text, scale: 2))
            return image.width
        }
        for (digits, sizing) in zip(Self.scriptDigits, CodeAlphabet.widestDigits) {
            #expect(digits.contains(sizing))
            let widths = try digits.map(width)
            let widest = try #require(widths.max())
            #expect(try width(sizing) >= widest, "\(String(digits)) are \(widths) wide")
        }
    }

    /// An invalid box differed from a focused one only by its edge's colour, which FieldSurface's own documentation
    /// calls not enough.
    @Test("With Differentiate Without Color, an invalid box shows the invalid symbol: it differs by more than colour")
    @MainActor
    func invalidSymbol() throws {
        func danger(differentiatesWithoutColor: Bool) throws -> Int {
            let box = CodeCharacterBox(character: "7", alphabet: .digits, isInvalid: true)
                .padding(12)
                .theme(.solid)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            let image = try #require(OffscreenDrawing.image(of: box, scale: 2))
            let pixels = try #require(Pixels(image))
            return pixels.count(of: Theme.solid.palette(for: .light).danger.text, inColumns: 0..<pixels.width)
        }
        let plain = try danger(differentiatesWithoutColor: false)
        let marked = try danger(differentiatesWithoutColor: true)
        #expect(marked > plain + 20, "the symbol adds danger's colour: \(plain) then \(marked)")
    }

    /// The invalid symbol sat on the box's corner, half of it outside: into the gap or the next box, or cut by a
    /// container that clips.
    @Test("With Differentiate Without Color, an invalid box's symbol draws inside the box", arguments: [
        DynamicTypeSize.large, .accessibility5
    ])
    @MainActor
    func invalidSymbolInside(textSize: DynamicTypeSize) throws {
        for character in ["7", nil] as [Character?] {
            let box = CodeCharacterBox(character: character, alphabet: .digits, isInvalid: true)
            let drawn = try ScriptDrawing.draw(box, textSize: textSize, differentiatesWithoutColor: true)
            #expect(!drawn.overflows, "\(String(describing: character)): \(drawn.reach)")
        }
    }

    /// The symbol, sized to the caption text style, grew with Dynamic Type and covered a typed digit at accessibility
    /// sizes, which the Mac, whose text doesn't grow, can't draw. The square it fits in sits wholly in the box's
    /// trailing padding, beside the character's space, so it can't reach the character however tall either is.
    @Test("An invalid box's symbol fits in the box's trailing padding at every density and text size, AX5 included")
    func invalidSymbolInPadding() {
        for density in Theme.Density.allCases {
            for textSize in DynamicTypeSize.allCases {
                let spacing = density.resolved(for: AccessibilityPreferences(dynamicTypeSize: textSize)).spacing
                let placement = CodeCharacterBoxLook.invalidSymbolPlacement(spacing: spacing)
                let padding = FieldLook.horizontalPadding(spacing)
                #expect(placement.inset > 0, "\(density) \(textSize)")
                #expect(placement.side + placement.inset <= padding, "\(density) \(textSize)")
                #expect(placement.side >= Self.smallestSymbol, "\(density) \(textSize): the symbol shows")
            }
        }
    }

    /// The smallest side, in points, an invalid box's symbol is drawn at: about the size of a badge's glyph.
    static let smallestSymbol: CGFloat = 8

    /// The symbol overlay was checked only for spilling outside the box, never for covering what's typed in it.
    @Test(
        "With Differentiate Without Color, an invalid box's symbol leaves its character uncovered",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    @MainActor
    func invalidSymbolClearOfCharacter(textSize: DynamicTypeSize) throws {
        let widest: [(Character, CodeAlphabet)] = [("W", .alphanumeric)]
            + CodeAlphabet.widestDigits.map { ($0, .digits) }
        for (character, alphabet) in widest {
            func drawn(_ character: Character?, differentiatesWithoutColor: Bool) throws -> ScriptDrawing.Drawn {
                let box = CodeCharacterBox(character: character, alphabet: alphabet, isInvalid: true)
                return try ScriptDrawing.draw(
                    box,
                    textSize: textSize,
                    differentiatesWithoutColor: differentiatesWithoutColor
                )
            }
            let shown = try drawn(character, differentiatesWithoutColor: false)
            let marked = try drawn(character, differentiatesWithoutColor: true)
            #expect(ScriptDrawing.differ(shown, marked), "the symbol draws: \(character)")
            #expect(marked.pixels.width == shown.pixels.width && marked.pixels.height == shown.pixels.height)
            let ink = ScriptDrawing.inkCovered(
                shown: shown,
                hidden: try drawn(nil, differentiatesWithoutColor: false),
                marked: marked
            )
            #expect(ink.count > 0, "the character draws: \(character)")
            #expect(ink.covered <= ScriptDrawing.noticeableDifference, "the symbol covers \(character)")
        }
    }
}
