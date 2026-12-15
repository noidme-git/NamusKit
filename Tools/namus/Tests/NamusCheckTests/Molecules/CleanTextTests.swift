import Testing
@testable import NamusCheck

/// The clean-text rule of the 0.1 format (11.7): what it refuses, from the lists of its section 2, and that it
/// refuses nothing else.
struct CleanTextTests {
    /// Every code point the rule refuses: each C0 control, tab, line feed and carriage return included; DEL and
    /// the C1 controls; the bidi marks, embeddings, overrides and isolates.
    static let refused: [ClosedRange<UInt32>] = [
        0x0000...0x001F, 0x007F...0x009F, 0x061C...0x061C, 0x200E...0x200F, 0x202A...0x202E, 0x2066...0x2069
    ]

    @Test func theRuleRefusesExactlyItsLists() {
        let values = UInt32(0)...0x2FFF
        let listed = values.filter { value in Self.refused.contains { $0.contains(value) } }
        #expect(values.filter(CleanText.isRefused) == listed)
    }

    /// The characters a writer needs, such as the joiners of Indic scripts and an emoji's selector, pass; one
    /// refused character anywhere in the text breaks the rule.
    @Test(arguments: [
        ("Acme", true), ("क्\u{200D}ष", true), ("❤\u{FE0F}", true), ("", true),
        ("\u{200F}Acme", false), ("Ac\u{0009}me", false), ("Acme\u{2066}", false), ("\u{0085}", false)
    ])
    func aTextMeetsTheRuleWhenItHoldsNoRefusedCharacter(text: String, meets: Bool) {
        #expect(CleanText.isMet(by: text) == meets)
    }
}
