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

    /// A box sized by "0" let a "W" of an alphanumeric code spill out of it.
    @Test("Every box of a code is sized by the widest character its alphabet holds")
    func sizing() {
        #expect(CodeAlphabet.digits.widestCharacter == "0")
        #expect(CodeAlphabet.alphanumeric.widestCharacter == "W")
    }
}
