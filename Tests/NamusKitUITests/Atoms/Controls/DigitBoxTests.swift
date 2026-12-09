import Testing
@testable import NamusKitUI

struct DigitBoxTests {
    @Test("A box shows its character whatever its focus, a caret where it's empty and focused, and else nothing")
    func content() {
        #expect(DigitBoxLook.content(character: "4", isFocused: false) == .character("4"))
        #expect(DigitBoxLook.content(character: "4", isFocused: true) == .character("4"))
        #expect(DigitBoxLook.content(character: nil, isFocused: true) == .caret)
        #expect(DigitBoxLook.content(character: nil, isFocused: false) == .empty)
    }
}
