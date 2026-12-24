import Foundation
import Testing
@testable import NamusKitUI

extension PluralWordsOrganismTests {
    /// A form field's counter, as each language reads it.
    struct Counter: CustomTestStringConvertible, Sendable {
        let language: String
        /// One character left, of 50 with 49 typed.
        let oneLeft: String
        /// 38 left, of 50 with 12 typed.
        let manyLeft: String
        /// One over, with 51 typed.
        let oneOver: String
        /// Two over, with 52 typed.
        let manyOver: String
        var testDescription: String { language }
    }

    @Test(
        "A form field's counter reads in each language's form for one character and for several, left and over",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Counter(
                language: "en",
                oneLeft: "1 character left",
                manyLeft: "38 characters left",
                oneOver: "1 character over the limit",
                manyOver: "2 characters over the limit"
            ),
            Counter(
                language: "hi",
                oneLeft: "1 अक्षर बाकी है",
                manyLeft: "38 अक्षर बाकी हैं",
                oneOver: "सीमा से 1 अक्षर ज़्यादा",
                manyOver: "सीमा से 2 अक्षर ज़्यादा"
            ),
            Counter(
                language: "ta",
                oneLeft: "1 எழுத்து மீதமுள்ளது",
                manyLeft: "38 எழுத்துகள் மீதமுள்ளன",
                oneOver: "வரம்பை விட 1 எழுத்து அதிகம்",
                manyOver: "வரம்பை விட 2 எழுத்துகள் அதிகம்"
            ),
            Counter(
                language: "te",
                oneLeft: "1 అక్షరం మిగిలి ఉంది",
                manyLeft: "38 అక్షరాలు మిగిలి ఉన్నాయి",
                oneOver: "పరిమితి కంటే 1 అక్షరం ఎక్కువ",
                manyOver: "పరిమితి కంటే 2 అక్షరాలు ఎక్కువ"
            )
        ]
    )
    func formFieldCounter(reading: Counter) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        func words(_ count: Int) -> String {
            BuiltStrings.string(FormFieldLook.counterWords(count: count, limit: 50), in: locale)
        }
        #expect(words(49) == reading.oneLeft)
        #expect(words(12) == reading.manyLeft)
        #expect(words(51) == reading.oneOver)
        #expect(words(52) == reading.manyOver)
        #expect(BuiltStrings.string(FormFieldLook.counter(count: 12, limit: 50), in: locale) == "12/50")
    }
}
