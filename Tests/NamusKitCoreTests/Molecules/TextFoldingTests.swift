import Foundation
import Testing
@testable import NamusKitCore

/// The one fold the kits match typed words with: what it makes one form, and what it leaves as it is.
struct TextFoldingTests {
    private func fold(_ text: String) -> String {
        TextFolding.fold(text, locale: nil)
    }

    @Test func caseAccentsAndWidthsFoldAway() {
        #expect(fold("Café ＨＥＬＬＯ Straße ﬁne") == "cafe hello strasse fine")
        #expect(TextFolding.fold("Marāthi", locale: Locale(identifier: "en_IN")) == "marathi")
    }

    @Test func whatIndianKeyboardsTypeDifferentlyIsOneForm() {
        #expect(fold("हिन्दी") == fold("हिंदी"))
        #expect(fold("सम्बन्ध") == fold("संबंध"))
        #expect(fold("चाँद") == fold("चांद"))
        #expect(fold("ज़िंदगी") == fold("जिंदगी"))
        #expect(fold("க\u{0BC6}\u{0BBE}") == fold("க\u{0BCA}"), "a Tamil vowel sign typed in two parts")
        #expect(fold("२०२४ ௨௦௨௪ ১২") == "2024 2024 12")
    }

    @Test func invisibleFormattingSkinTonesAndVariationSelectorsFoldAway() {
        #expect(fold("infor\u{AD}mation") == "information")
        #expect(fold("👍🏽") == fold("👍"))
        #expect(fold("❤️") == fold("❤"))
    }

    @Test func spacesLineBreaksAndPunctuationStay() {
        #expect(fold("North gate,\nsouth gate!") == "north gate,\nsouth gate!")
        #expect(TextFolding.fold("North gate,\nसाउथ", locale: Locale(identifier: "hi_IN")) == "north gate,\nसाउथ")
    }

    @Test func aWordTypedPartWayThroughAJoinedLetterIsFound() {
        let text = fold("हिन्दी")
        for typed in ["हि", "हिन", "हिन्", "हिं", "हिन्द", "हिंदी"] {
            #expect(TextFolding.finds(fold(typed), in: text), "\(typed)")
        }
        #expect(!TextFolding.finds(fold("हिन्दु"), in: text))
        #expect(TextFolding.finds("gate", in: fold("North Gate")))
        #expect(!TextFolding.finds("gates", in: fold("North Gate")))
    }

    @Test func aWordEndingInANasalStandsForItsJoinedForm() {
        #expect(TextFolding.anusvaraForm(ofPrefix: "हिन") == "हिं")
        #expect(TextFolding.anusvaraForm(ofPrefix: "हिन्") == "हिं")
        #expect(TextFolding.anusvaraForm(ofPrefix: "न") == nil, "a nasal with no letter before it")
        #expect(TextFolding.anusvaraForm(ofPrefix: "gate") == nil)
    }

    // MARK: Word starts

    /// Typed words, each with a text where it starts a word.
    static let wordStarts: [(typed: String, text: String)] = [
        ("gate", "North Gate"),
        ("bike", "Folding e-bike"),
        ("自行车", "二手自行车"),
        ("自転車", "中古の自転車"),
        ("จักรยาน", "ขายจักรยานมือสอง"),
        ("bike", "二手bike"),
        ("🎉", "Bicycle party🎉"),
        ("party", "🎉party"),
        ("हिन्", "हिन्दी किताबें"),
        ("किताब", "हिन्दी किताबें")
    ]

    /// Typed words, each with a text that holds it only inside a word.
    static let insideWords: [(typed: String, text: String)] = [
        ("ate", "North Gate"),
        ("cycle", "Road bicycle"),
        ("ताबें", "हिन्दी किताबें")
    ]

    @Test(arguments: wordStarts)
    func aTypedWordIsFoundWhereAWordStarts(_ typed: String, _ text: String) {
        #expect(TextFolding.findsAtWordStart(fold(typed), in: fold(text)))
    }

    @Test(arguments: insideWords)
    func aTypedWordInsideAWordIsNotFoundAtAWordStart(_ typed: String, _ text: String) {
        #expect(TextFolding.finds(fold(typed), in: fold(text)), "the text holds it")
        #expect(!TextFolding.findsAtWordStart(fold(typed), in: fold(text)))
    }
}
