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

    // MARK: Pieces

    /// Texts in every script and form the fold reads: the fold vectors' samples, and words where it joins or drops
    /// what a keyboard typed in parts, at a piece's edge too.
    static let corpus: [String] = FoldVectorTests.samples.map(\.text) + [
        "Café ＨＥＬＬＯ Straße ﬁne", "हिन्दी सम्बन्ध चाँद ज़िंदगी", "\u{0301}x", "⑩ ❶ ９\u{FE0F}\u{20E3}",
        "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} \u{1F1EE}\u{1F1F3} ok", "\u{200D}9\u{200D}8", "ｶﾞ",
        "North gate,\nसाउथ", ""
    ]

    /// Texts whose characters the fold reads with the character before them: a mark that follows a line break, and
    /// a nasal joined to a consonant past a non-joiner.
    static let readInContext = [
        "\n\u{0301}x", "a\r\n\u{0302}\u{0301}b", "\n\u{0BBE}\u{0B95}", "\u{0928}\u{094D}\u{200C}\u{0926}"
    ]

    @Test(arguments: corpus + readInContext)
    func thePiecesFoldToWhatTheFoldMakes(_ text: String) {
        let pieces = TextFolding.pieces(of: text[...], locale: nil)
        #expect(pieces.map(\.folded).joined() == fold(text))
    }

    /// Each piece is one character of the text, folded alone, except where the fold reads it with the character
    /// before it (see the tests below).
    @Test(arguments: corpus)
    func eachPieceIsOneCharacterOfTheTextFoldedAlone(_ text: String) {
        let pieces = TextFolding.pieces(of: text[...], locale: nil)
        #expect(pieces.map { String(text[$0.source]) } == text.map { String($0) })
        for piece in pieces {
            let character = String(text[piece.source])
            #expect(piece.folded == fold(character), "\(character.unicodeScalars.map(\.value))")
        }
    }

    @Test func thePiecesOfAPartOfATextPointIntoTheWholeText() {
        let text = "Ｃafé ＬＯＴ\u{00AD}ＴＥＲＹ \u{1F469}\u{200D}\u{1F467}9"
        let part = text.dropFirst(5)
        let pieces = TextFolding.pieces(of: part, locale: nil)
        #expect(pieces.map { String(text[$0.source]) } == part.map { String($0) })
        #expect(pieces.first?.source.lowerBound == part.startIndex)
        #expect(pieces.last?.source.upperBound == text.endIndex)
        #expect(pieces.map(\.folded).joined() == "lottery \u{1F469}\u{1F467}9")
    }

    @Test func aMarkAfterALineBreakFoldsAsItDoesInTheText() {
        // A mark after a line break is a character of its own; the fold of the whole text drops an accent there, and
        // keeps one at the start of the text, where nothing comes before it.
        #expect(TextFolding.pieces(of: "\n\u{0301}x"[...], locale: nil).map(\.folded) == ["\n", "", "x"])
        #expect(TextFolding.pieces(of: "\u{0301}x"[...], locale: nil).map(\.folded) == ["\u{0301}", "x"])
    }

    @Test func aPieceFoldsInTheLocaleItsGiven() {
        let pieces = TextFolding.pieces(of: "Marāthi"[...], locale: Locale(identifier: "en_IN"))
        #expect(pieces.map(\.folded).joined() == TextFolding.fold("Marāthi", locale: Locale(identifier: "en_IN")))
    }

    @Test func aNasalJoinedAcrossPiecesStaysWithItsOwnPiece() {
        // A non-joiner ends a character, so the nasal and the consonant it joins sit in two pieces: the anusvara the
        // fold writes for the nasal is the first piece's.
        let text = "\u{0928}\u{094D}\u{200C}\u{0926}"
        let pieces = TextFolding.pieces(of: text[...], locale: nil)
        #expect(pieces.map(\.folded) == ["\u{0902}", "\u{0926}"])
        #expect(pieces.map(\.folded).joined() == fold(text))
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
