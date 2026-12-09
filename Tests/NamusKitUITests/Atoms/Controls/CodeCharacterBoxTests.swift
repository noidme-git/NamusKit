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
    @Test("Every box of a code is sized by the characters its alphabet holds, in each script's digits")
    func sizing() {
        let digits = CodeAlphabet.digits.sizingCharacters
        #expect(digits.count == 40)
        #expect(["0", "9", "०", "९", "௦", "௯", "౦", "౯"].allSatisfy(digits.contains))
        #expect(CodeAlphabet.alphanumeric.sizingCharacters == ["W"] + digits)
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
}
