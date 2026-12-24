import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitSearch

/// The relay vectors' `tokens` area: the tokens the Tokenizer reads in text of each script a relay's detectors and
/// index read, each with its key and where it is, so a relay splits and folds words as the kits do. A token's place is
/// a range of UTF-8 byte offsets into the text, the end left out, so a relay that reads text as bytes needs no
/// conversion. Each sample holds what the Tokenizer's rules say it reads, and the area's committed file holds what the
/// Tokenizer makes on the system that wrote it. The words are made up.
struct TokenVectorTests {
    /// A token as the area writes it: its key, and the UTF-8 byte offsets of its start and of the byte after its end.
    struct VectorToken: Encodable, Equatable, Sendable, CustomTestStringConvertible {
        let key: String
        let start: Int
        let end: Int

        var testDescription: String { "\(key) at \(start)..<\(end)" }

        init(_ key: String, _ bytes: Range<Int>) {
            self.key = key
            start = bytes.lowerBound
            end = bytes.upperBound
        }
    }

    /// One input and the tokens the Tokenizer's rules read in it.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let text: String
        let tokens: [VectorToken]

        var testDescription: String { name }

        init(_ name: String, _ text: String, _ tokens: [VectorToken]) {
            self.name = name
            self.text = text
            self.tokens = tokens
        }
    }

    static let samples: [Sample] = latin + devanagari + otherIndicScripts + digits + emoji + invisibleFormatting
        + withoutSpaces + together

    /// The tokens the Tokenizer reads in `text`, each placed by UTF-8 byte offsets.
    static func tokens(in text: String) -> [VectorToken] {
        let bytes = text.utf8
        return Tokenizer.tokens(in: text).map { token in
            let start = bytes.distance(from: bytes.startIndex, to: token.range.lowerBound)
            let end = bytes.distance(from: bytes.startIndex, to: token.range.upperBound)
            return VectorToken(token.key, start..<end)
        }
    }

    @Test(arguments: samples)
    func eachSampleReadsAsTheRulesSay(_ sample: Sample) {
        #expect(Self.tokens(in: sample.text) == sample.tokens)
    }

    @Test func aTokensBytesAreTheTextItWasReadFrom() {
        let text = "Fenré \u{0915}\u{094B}\u{0932}\u{094D}\u{092E}\u{093E} \u{1F327}"
        let bytes = Array(text.utf8)
        let read = Self.tokens(in: text).map { String(bytes: bytes[$0.start..<$0.end], encoding: .utf8) }
        #expect(read == ["Fenré", "\u{0915}\u{094B}\u{0932}\u{094D}\u{092E}\u{093E}", "\u{1F327}"])
    }

    @Test func theTokensAreaIsWhatTheKitMakes() throws {
        let cases = Self.samples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: ["text": sample.text],
                expect: ["tokens": Self.tokens(in: sample.text)]
            )
        }
        try RelayVectors.check(area: "tokens", cases)
    }
}

// MARK: - The samples, by script

extension TokenVectorTests {
    static let latin = [
        Sample(
            "latin-words-and-punctuation",
            "Velmo, tarsk-grun!",
            [VectorToken("velmo", 0..<5), VectorToken("tarsk", 7..<12), VectorToken("grun", 13..<17)]
        ),
        Sample(
            "latin-letters-and-digits-are-one-word",
            "velmo42 7b",
            [VectorToken("velmo42", 0..<7), VectorToken("7b", 8..<10)]
        ),
        Sample("latin-accents", "Fenré Grûmv", [VectorToken("fenre", 0..<6), VectorToken("grumv", 7..<13)]),
        Sample("latin-accent-typed-in-two-parts", "Kure\u{0301}p", [VectorToken("kurep", 0..<7)]),
        Sample("latin-sharp-s", "Draßel", [VectorToken("drassel", 0..<7)]),
        Sample(
            "latin-width-forms",
            "\u{FF36}\u{FF25}\u{FF2C}\u{3000}\u{FF4D}\u{FF4F}",
            [VectorToken("vel", 0..<9), VectorToken("mo", 12..<18)]
        ),
        Sample("latin-ligature", "\u{FB01}rnel", [VectorToken("firnel", 0..<7)])
    ]

    static let devanagari = [
        Sample(
            "devanagari-words-keep-their-vowel-signs-and-viramas",
            "\u{0915}\u{094B}\u{0932}\u{094D}\u{092E}\u{093E} \u{0917}\u{094B}\u{0930}\u{092D}",
            [
                VectorToken("\u{0915}\u{094B}\u{0932}\u{094D}\u{092E}\u{093E}", 0..<18),
                VectorToken("\u{0917}\u{094B}\u{0930}\u{092D}", 19..<31)
            ]
        ),
        Sample(
            "devanagari-nukta",
            "\u{091C}\u{093C}\u{094B}\u{0930}\u{092A}",
            [VectorToken("\u{091C}\u{094B}\u{0930}\u{092A}", 0..<15)]
        ),
        Sample(
            "devanagari-nukta-letter",
            "\u{095B}\u{094B}\u{0930}\u{092A}",
            [VectorToken("\u{091C}\u{094B}\u{0930}\u{092A}", 0..<12)]
        ),
        Sample(
            "devanagari-chandrabindu",
            "\u{0917}\u{093E}\u{0901}\u{0930}\u{0935}",
            [VectorToken("\u{0917}\u{093E}\u{0902}\u{0930}\u{0935}", 0..<15)]
        ),
        Sample(
            "devanagari-nasal-with-virama-before-a-consonant",
            "\u{092A}\u{0928}\u{094D}\u{0926}\u{093E}\u{0930}",
            [VectorToken("\u{092A}\u{0902}\u{0926}\u{093E}\u{0930}", 0..<18)]
        ),
        Sample(
            "devanagari-nasal-with-virama-ending-a-word",
            "\u{0924}\u{094B}\u{092E}\u{094D}",
            [VectorToken("\u{0924}\u{094B}\u{092E}\u{094D}", 0..<12)]
        )
    ]

    static let otherIndicScripts = [
        Sample(
            "tamil-vowel-sign-o-in-two-parts",
            "\u{0B95}\u{0BC6}\u{0BBE}\u{0BB0}\u{0BB5}\u{0BBF}",
            [VectorToken("\u{0B95}\u{0BCA}\u{0BB0}\u{0BB5}\u{0BBF}", 0..<18)]
        ),
        Sample(
            "tamil-words-keep-their-vowel-signs-and-pulli",
            "\u{0BA4}\u{0BCA}\u{0BB2}\u{0BCD}\u{0B95}\u{0BC0}, \u{0BAE}\u{0BC1}\u{0BB0}\u{0BB5}\u{0BC1}",
            [
                VectorToken("\u{0BA4}\u{0BCA}\u{0BB2}\u{0BCD}\u{0B95}\u{0BC0}", 0..<18),
                VectorToken("\u{0BAE}\u{0BC1}\u{0BB0}\u{0BB5}\u{0BC1}", 20..<35)
            ]
        ),
        Sample(
            "telugu-vowel-sign-ai-in-two-parts",
            "\u{0C2E}\u{0C46}\u{0C56}\u{0C15}\u{0C4A}",
            [VectorToken("\u{0C2E}\u{0C48}\u{0C15}\u{0C4A}", 0..<15)]
        ),
        Sample(
            "telugu-word-keeps-its-vowel-signs-and-virama",
            "\u{0C24}\u{0C4A}\u{0C32}\u{0C4D}\u{0C15}\u{0C40}",
            [VectorToken("\u{0C24}\u{0C4A}\u{0C32}\u{0C4D}\u{0C15}\u{0C40}", 0..<18)]
        ),
        Sample(
            "bengali-nukta-letter",
            "\u{09DF}\u{09C1}\u{09B2}\u{09BF}",
            [VectorToken("\u{09AF}\u{09C1}\u{09B2}\u{09BF}", 0..<12)]
        ),
        Sample(
            "bengali-word-keeps-its-vowel-signs-and-virama",
            "\u{0995}\u{09BF}\u{09B2}\u{09CD}\u{09AE}\u{09BE}",
            [VectorToken("\u{0995}\u{09BF}\u{09B2}\u{09CD}\u{09AE}\u{09BE}", 0..<18)]
        ),
        Sample(
            "gurmukhi-nukta-letter",
            "\u{0A59}\u{0A4B}\u{0A2E}\u{0A40}",
            [VectorToken("\u{0A16}\u{0A4B}\u{0A2E}\u{0A40}", 0..<12)]
        ),
        Sample(
            "gurmukhi-word-keeps-its-vowel-signs",
            "\u{0A24}\u{0A4B}\u{0A32}\u{0A15}\u{0A40}",
            [VectorToken("\u{0A24}\u{0A4B}\u{0A32}\u{0A15}\u{0A40}", 0..<15)]
        )
    ]

    static let digits = [
        Sample(
            "digits-devanagari",
            "\u{0967}\u{0968}\u{0969} \u{096A}\u{096B}",
            [VectorToken("123", 0..<9), VectorToken("45", 10..<16)]
        ),
        Sample("digits-tamil", "\u{0BE7}\u{0BE8}\u{0BE9}", [VectorToken("123", 0..<9)]),
        Sample("digits-telugu", "\u{0C67}\u{0C68}\u{0C69}", [VectorToken("123", 0..<9)]),
        Sample("digits-bengali", "\u{09E7}\u{09E8}\u{09E9}", [VectorToken("123", 0..<9)]),
        Sample("digits-gurmukhi", "\u{0A67}\u{0A68}\u{0A69}", [VectorToken("123", 0..<9)]),
        Sample(
            "digits-fullwidth-and-circled",
            "\u{FF11}\u{FF12} \u{2460}\u{2461}",
            [VectorToken("12", 0..<6), VectorToken("12", 7..<13)]
        ),
        Sample(
            "a-key-drops-what-a-compatibility-form-brings",
            "\u{2474} \u{2488}",
            [VectorToken("1", 0..<3), VectorToken("1", 4..<7)]
        ),
        Sample(
            "digits-inside-a-word",
            "\u{0915}\u{094B}\u{0932}\u{0967}\u{0968}",
            [VectorToken("\u{0915}\u{094B}\u{0932}12", 0..<15)]
        )
    ]

    static let emoji = [
        Sample(
            "emoji-after-a-word",
            "velmo\u{1F327} tarsk",
            [VectorToken("velmo", 0..<5), VectorToken("\u{1F327}", 5..<9), VectorToken("tarsk", 10..<15)]
        ),
        Sample(
            "emoji-one-after-another",
            "\u{1F389}\u{1F389}",
            [VectorToken("\u{1F389}", 0..<4), VectorToken("\u{1F389}", 4..<8)]
        ),
        Sample("emoji-skin-tone", "\u{1F44D}\u{1F3FD}", [VectorToken("\u{1F44D}", 0..<8)]),
        Sample("emoji-variation-selector", "\u{2764}\u{FE0F}", [VectorToken("\u{2764}", 0..<6)]),
        Sample(
            "emoji-zero-width-joiner-sequence",
            "\u{1F469}\u{200D}\u{1F4BB}",
            [VectorToken("\u{1F469}\u{1F4BB}", 0..<11)]
        ),
        Sample("emoji-keycap-is-its-digit", "1\u{FE0F}\u{20E3} #\u{FE0F}\u{20E3}", [VectorToken("1", 0..<7)]),
        // An unassigned pair, so it names no country.
        Sample("emoji-regional-indicator-pair", "\u{1F1FD}\u{1F1FD}", [VectorToken("\u{1F1FD}\u{1F1FD}", 0..<8)])
    ]

    static let invisibleFormatting = [
        Sample("soft-hyphen-inside-a-word", "vel\u{00AD}mora", [VectorToken("velmora", 0..<9)]),
        Sample("word-joiner-inside-a-word", "tor\u{2060}vel", [VectorToken("torvel", 0..<9)]),
        Sample("direction-marks-before-and-inside-a-word", "\u{200F}vel\u{200E}mo", [VectorToken("velmo", 3..<11)]),
        Sample(
            "formatting-after-a-word-is-in-its-range",
            "velmo\u{200E} tarsk",
            [VectorToken("velmo", 0..<8), VectorToken("tarsk", 9..<14)]
        ),
        Sample("formatting-outside-a-word-is-no-token", "\u{FEFF}grun \u{2060}", [VectorToken("grun", 3..<7)]),
        Sample(
            "joiner-inside-a-conjunct",
            "\u{0915}\u{094D}\u{200D}\u{0937}\u{094B}\u{0932}",
            [VectorToken("\u{0915}\u{094D}\u{0937}\u{094B}\u{0932}", 0..<18)]
        ),
        Sample(
            "non-joiner-inside-a-word",
            "\u{0C24}\u{0C32}\u{0C4D}\u{200C}\u{0C15}\u{0C40}",
            [VectorToken("\u{0C24}\u{0C32}\u{0C4D}\u{0C15}\u{0C40}", 0..<18)]
        ),
        Sample(
            "zero-width-space-separates-words",
            "velmo\u{200B}tarsk",
            [VectorToken("velmo", 0..<5), VectorToken("tarsk", 8..<13)]
        ),
        Sample(
            "invisible-operators-separate-words",
            "f\u{2061}x a\u{2062}b c\u{2063}d e\u{2064}g",
            [
                VectorToken("f", 0..<1), VectorToken("x", 4..<5), VectorToken("a", 6..<7), VectorToken("b", 10..<11),
                VectorToken("c", 12..<13), VectorToken("d", 16..<17), VectorToken("e", 18..<19),
                VectorToken("g", 22..<23)
            ]
        )
    ]

    static let withoutSpaces = [
        Sample(
            "han-read-a-character-at-a-time",
            "\u{5C71}\u{6C34}\u{6728}",
            [VectorToken("\u{5C71}", 0..<3), VectorToken("\u{6C34}", 3..<6), VectorToken("\u{6728}", 6..<9)]
        ),
        Sample(
            "kana-read-a-character-at-a-time",
            "\u{306C}\u{3082}\u{3055}",
            [VectorToken("\u{306C}", 0..<3), VectorToken("\u{3082}", 3..<6), VectorToken("\u{3055}", 6..<9)]
        ),
        Sample(
            "thai-read-a-character-at-a-time",
            "\u{0E01}\u{0E02}\u{0E04}",
            [VectorToken("\u{0E01}", 0..<3), VectorToken("\u{0E02}", 3..<6), VectorToken("\u{0E04}", 6..<9)]
        ),
        Sample(
            "a-character-without-spaces-ends-a-word",
            "velmo\u{5C71}tarsk",
            [VectorToken("velmo", 0..<5), VectorToken("\u{5C71}", 5..<8), VectorToken("tarsk", 8..<13)]
        )
    ]

    static let together = [
        Sample(
            "scripts-emoji-and-digits-together",
            "Fenré \u{0915}\u{094B}\u{0932}\u{094D}\u{092E}\u{093E} \u{1F327} \u{0967}\u{0968}",
            [
                VectorToken("fenre", 0..<6), VectorToken("\u{0915}\u{094B}\u{0932}\u{094D}\u{092E}\u{093E}", 7..<25),
                VectorToken("\u{1F327}", 26..<30), VectorToken("12", 31..<37)
            ]
        ),
        Sample("only-spaces-and-punctuation", "  ?! \u{2014} \u{00AB}\u{00BB}", [])
    ]
}
