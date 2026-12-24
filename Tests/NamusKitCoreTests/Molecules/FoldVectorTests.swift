import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing

/// The relay vectors' `fold` area: what Core's one fold, with no locale, makes of text in each script a relay's
/// detectors and index read, so a relay folds as the kits do. Each sample holds what the fold's rules say it folds
/// to, and the area's committed file holds what the fold makes on the system that wrote it.
struct FoldVectorTests {
    /// One input and what the fold's rules make of it. Inputs are neutral words, typed the ways keyboards differ.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let text: String
        let folded: String

        var testDescription: String { name }

        init(_ name: String, _ text: String, _ folded: String) {
            self.name = name
            self.text = text
            self.folded = folded
        }
    }

    static let samples: [Sample] = latin + devanagari + otherIndicScripts + digits + emoji + invisibleFormatting

    static let latin = [
        Sample("latin-plain", "North Gate 42", "north gate 42"),
        Sample("latin-accents", "Café Crème Brûlée", "cafe creme brulee"),
        Sample("latin-accent-typed-in-two-parts", "Cafe\u{0301}", "cafe"),
        Sample("latin-sharp-s", "Straße", "strasse"),
        Sample("latin-width-forms", "ＷＩＤＥ\u{3000}ｔｅｘｔ", "wide text"),
        Sample("latin-ligature", "\u{FB01}eld", "field"),
        Sample("latin-spaces-line-breaks-and-punctuation-stay", "Café, open!\nYes.", "cafe, open!\nyes.")
    ]

    static let devanagari = [
        Sample("devanagari-nukta", "\u{091C}\u{093C}\u{092E}\u{0940}\u{0928}", "\u{091C}\u{092E}\u{0940}\u{0928}"),
        Sample("devanagari-nukta-letter", "\u{095B}\u{092E}\u{0940}\u{0928}", "\u{091C}\u{092E}\u{0940}\u{0928}"),
        Sample("devanagari-chandrabindu", "\u{091A}\u{093E}\u{0901}\u{0926}", "\u{091A}\u{093E}\u{0902}\u{0926}"),
        Sample(
            "devanagari-nasal-with-virama-before-a-consonant",
            "\u{0920}\u{0923}\u{094D}\u{0921}\u{093E}",
            "\u{0920}\u{0902}\u{0921}\u{093E}"
        ),
        Sample(
            "devanagari-two-nasals-with-viramas",
            "\u{0938}\u{092E}\u{094D}\u{092C}\u{0928}\u{094D}\u{0927}",
            "\u{0938}\u{0902}\u{092C}\u{0902}\u{0927}"
        ),
        Sample(
            "devanagari-nasal-with-virama-ending-a-word",
            "\u{0905}\u{0939}\u{092E}\u{094D}",
            "\u{0905}\u{0939}\u{092E}\u{094D}"
        ),
        Sample(
            "devanagari-conjunct-keeps-its-virama",
            "\u{0915}\u{094D}\u{0937}\u{092E}\u{093E}",
            "\u{0915}\u{094D}\u{0937}\u{092E}\u{093E}"
        )
    ]

    static let otherIndicScripts = [
        Sample(
            "tamil-vowel-sign-o-in-two-parts",
            "\u{0B95}\u{0BC6}\u{0BBE}\u{0B9F}\u{0BBF}",
            "\u{0B95}\u{0BCA}\u{0B9F}\u{0BBF}"
        ),
        Sample(
            "tamil-vowel-sign-oo-in-two-parts",
            "\u{0B95}\u{0BC7}\u{0BBE}\u{0BB2}\u{0BAE}\u{0BCD}",
            "\u{0B95}\u{0BCB}\u{0BB2}\u{0BAE}\u{0BCD}"
        ),
        Sample(
            "tamil-vowel-sign-au-in-two-parts",
            "\u{0BAA}\u{0BC6}\u{0BD7}\u{0BB0}\u{0BCD}\u{0BA3}\u{0BAE}\u{0BBF}",
            "\u{0BAA}\u{0BCC}\u{0BB0}\u{0BCD}\u{0BA3}\u{0BAE}\u{0BBF}"
        ),
        Sample(
            "tamil-word-keeps-its-vowel-signs",
            "\u{0BAA}\u{0BB3}\u{0BCD}\u{0BB3}\u{0BBF}",
            "\u{0BAA}\u{0BB3}\u{0BCD}\u{0BB3}\u{0BBF}"
        ),
        Sample("telugu-vowel-sign-ai-in-two-parts", "\u{0C2A}\u{0C46}\u{0C56}\u{0C28}", "\u{0C2A}\u{0C48}\u{0C28}"),
        Sample(
            "telugu-word-keeps-its-vowel-signs",
            "\u{0C2A}\u{0C41}\u{0C38}\u{0C4D}\u{0C24}\u{0C15}\u{0C02}",
            "\u{0C2A}\u{0C41}\u{0C38}\u{0C4D}\u{0C24}\u{0C15}\u{0C02}"
        ),
        Sample("bengali-nukta-letter", "\u{09A8}\u{09DF}\u{09A8}", "\u{09A8}\u{09AF}\u{09A8}"),
        Sample("gurmukhi-nukta-letter", "\u{0A59}\u{0A2C}\u{0A30}", "\u{0A16}\u{0A2C}\u{0A30}")
    ]

    static let digits = [
        Sample("digits-devanagari", "\u{0968}\u{0966}\u{0968}\u{096A}", "2024"),
        Sample("digits-tamil", "\u{0BE7}\u{0BE8}\u{0BE9}", "123"),
        Sample("digits-telugu", "\u{0C67}\u{0C68}\u{0C69}", "123"),
        Sample("digits-bengali", "\u{09E7}\u{09E8}\u{09E9}", "123"),
        Sample("digits-gurmukhi", "\u{0A67}\u{0A68}\u{0A69}", "123"),
        Sample("digits-arabic-indic", "\u{0664}\u{0665}\u{0666}", "456"),
        Sample("digits-fullwidth-and-mathematical", "\u{FF11}\u{FF12} \u{1D7D1}\u{1D7D2}", "12 34"),
        Sample("digits-circled", "\u{2460}\u{2461}", "12")
    ]

    static let emoji = [
        Sample("emoji-skin-tone", "\u{1F44D}\u{1F3FD}", "\u{1F44D}"),
        Sample("emoji-variation-selector", "\u{2764}\u{FE0F}", "\u{2764}"),
        Sample("emoji-keycap", "1\u{FE0F}\u{20E3} #\u{FE0F}\u{20E3}", "1 #"),
        Sample("emoji-zero-width-joiner", "\u{1F469}\u{200D}\u{1F4BB}", "\u{1F469}\u{1F4BB}"),
        Sample("emoji-among-words", "Rain \u{1F327} today", "rain \u{1F327} today")
    ]

    static let invisibleFormatting = [
        Sample("joiner-inside-a-conjunct", "\u{0915}\u{094D}\u{200D}\u{0937}", "\u{0915}\u{094D}\u{0937}"),
        Sample("non-joiner-inside-a-conjunct", "\u{0915}\u{094D}\u{200C}\u{0937}", "\u{0915}\u{094D}\u{0937}"),
        Sample("direction-marks", "\u{200F}north\u{200E} \u{2067}gate\u{2069}", "north gate"),
        Sample("soft-hyphen", "infor\u{00AD}mation", "information"),
        Sample("zero-width-space", "rain\u{200B}fall", "rainfall"),
        Sample("byte-order-mark-and-word-joiner", "\u{FEFF}word\u{2060}s", "words")
    ]

    @Test(arguments: samples)
    func eachSampleFoldsAsTheRulesSay(_ sample: Sample) {
        #expect(TextFolding.fold(sample.text, locale: nil) == sample.folded)
    }

    @Test func theFoldAreaIsWhatTheKitMakes() throws {
        let cases = Self.samples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: ["text": sample.text],
                expect: ["folded": TextFolding.fold(sample.text, locale: nil)]
            )
        }
        try RelayVectors.check(area: "fold", cases)
    }
}
