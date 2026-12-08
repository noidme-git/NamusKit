import Foundation
import Testing
@testable import NamusKitSearch

/// How text becomes the keys the index stores and queries look for.
struct TokenizerTests {
    @Test func wordsInIndianScriptsKeepTheirVowelSignsAndViramas() {
        #expect(keys("नमस्ते दोस्तों!") == ["नमस्ते", "दोस्तों"])
        #expect(keys("வணக்கம், நண்பர்களே") == ["வணக்கம்", "நண்பர்களே"])
        #expect(keys("నమస్కారం స్నేహితులారా") == ["నమస్కారం", "స్నేహితులారా"])
    }

    @Test func caseAccentsWidthAndLigaturesDontCount() {
        #expect(keys("Café, ＨＥＬＬＯ ﬁne Straße Việt ℌello") == ["cafe", "hello", "fine", "strasse", "viet", "hello"])
        #expect(keys("CAFE\u{0301}") == ["cafe"])
    }

    @Test(arguments: [
        // Hindi: a nasal with a virama, a nukta (precomposed and typed apart), a chandrabindu, a joiner.
        ("हिन्दी", "हिंदी"), ("सम्बन्ध", "संबंध"), ("चाँद", "चांद"), ("ज़िंदगी", "जिंदगी"),
        ("ज\u{093C}िंदगी", "ज़िंदगी"), ("क्\u{200D}षमा", "क्षमा"),
        // Tamil: a vowel sign typed in two parts, a non-joiner.
        ("க\u{0BC6}\u{0BBE}ண்டு", "கொண்டு"), ("ந\u{200C}ன்றி", "நன்றி"),
        // Telugu: a vowel sign typed in two parts, a non-joiner.
        ("క\u{0C46}\u{0C56}లాస్", "కైలాస్"), ("నమస్\u{200C}కారం", "నమస్కారం"),
        // Digits in every script.
        ("२०२४", "2024"), ("௨௦௨௪", "2024"), ("౨౦౨౪", "2024"), ("２０２４", "2024")
    ])
    func wordsTypedDifferentlyHaveOneKey(typed: String, other: String) {
        #expect(keys(typed) == keys(other))
        #expect(keys(typed).count == 1)
    }

    @Test func invisibleFormattingInsideAWordIsPartOfIt() {
        #expect(keys("infor\u{AD}mation") == ["information"])
        #expect(keys("book\u{2060}case \u{FEFF}hall") == ["bookcase", "hall"])
        #expect(keys("\u{AD} gate \u{2060}") == ["gate"])
    }

    @Test func zeroWidthSpacesAndInvisibleOperatorsSeparateWords() {
        #expect(keys("north\u{200B}gate") == ["north", "gate"])
        #expect(keys("f\u{2061}x a\u{2062}b") == ["f", "x", "a", "b"])
    }

    @Test func emojiAreTokensOfTheirOwn() {
        #expect(keys("party🎉 time") == ["party", "🎉", "time"])
        #expect(keys("🎉🎉") == ["🎉", "🎉"])
        #expect(keys("🎂Happy birthday") == ["🎂", "happy", "birthday"])
    }

    @Test func skinTonesAndVariationSelectorsDontCount() {
        #expect(keys("👍🏽") == keys("👍"))
        #expect(keys("👍🏿") == keys("👍🏻"))
        #expect(keys("❤️") == keys("❤"))
        #expect(keys("☺️") == keys("☺"))
    }

    @Test func anEmojiSequenceIsOneToken() {
        #expect(keys("👨‍👩‍👧").count == 1)
        #expect(keys("🇮🇳").count == 1)
        #expect(keys("🇮🇳 🇯🇵") == [keys("🇮🇳")[0], keys("🇯🇵")[0]])
        #expect(keys("🇮🇳") != keys("🇯🇵"))
    }

    @Test func aKeycapIsItsDigit() {
        #expect(keys("1️⃣") == ["1"])
        #expect(keys("#️⃣").isEmpty)
    }

    @Test func symbolsThatArentEmojiArentWords() {
        #expect(keys("§ 2026 · 50% off & more → 30°") == ["2026", "50", "off", "more", "30"])
    }

    @Test func punctuationSeparatesWords() {
        #expect(keys("e-mail me: alice@example.com, OK?") == ["e", "mail", "me", "alice", "example", "com", "ok"])
        #expect(keys("don't") == ["don", "t"])
        #expect(keys("snake_case") == ["snake", "case"])
    }

    @Test func scriptsWithoutSpacesAreReadACharacterAtATime() {
        #expect(keys("我们明天见") == ["我", "们", "明", "天", "见"])
        #expect(keys("こんにちは") == ["こ", "ん", "に", "ち", "は"])
        #expect(keys("ｶﾞ") == keys("ガ"))
        #expect(keys("สวัสดี").count == 4)
        // Korean puts spaces between words, so its words stay whole.
        #expect(keys("안녕하세요 친구") == ["안녕하세요", "친구"])
    }

    @Test func nothingButSpacesAndPunctuationHasNoKeys() {
        #expect(keys("").isEmpty)
        #expect(keys("  \n\t ").isEmpty)
        #expect(keys("?!… — «»").isEmpty)
        #expect(keys("\u{200D}\u{FE0F}\u{0301}").isEmpty)
    }

    @Test(arguments: [
        "⑴ ⒜ ½ ﷺ ㍿ 𝐀𝐁𝐂 ℌ Ⅻ",
        "hello\u{0000}world\u{0007}",
        "a\u{00A0}b\u{2003}c\u{3000}d",
        "🏴󠁧󠁢󠁳󠁣󠁴󠁿 👩🏽‍🦰 🧑‍🤝‍🧑"
    ])
    func keysNeverHoldSpacesOrASCIIPunctuation(text: String) {
        for key in keys(text) {
            #expect(!key.isEmpty)
            #expect(!key.unicodeScalars.contains { $0.properties.isWhitespace })
            let isPunctuation = { (scalar: Unicode.Scalar) in
                scalar.isASCII && !(scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
            }
            #expect(!key.unicodeScalars.contains(where: isPunctuation))
            #expect(!key.unicodeScalars.contains { ("A"..."Z").contains($0) })
        }
    }

    @Test func tokensSayWhereTheyAreInTheText() {
        let text = "Hi नमस्ते, party🎉!"
        let found = Tokenizer.tokens(in: text).map { String(text[$0.range]) }
        #expect(found == ["Hi", "नमस्ते", "party", "🎉"])
    }

    @Test func aWordAtTheEndOfTheTextIsRead() {
        let text = "the north gate"
        #expect(Tokenizer.tokens(in: text).last.map { String(text[$0.range]) } == "gate")
    }
}
