import SwiftUI
import Testing
@testable import NamusKitUI

/// What a breakdown's count says in each language, and the digits it's drawn in.
extension MatchBreakdownTests {
    /// `total` criteria, the first `matching` of them matching and the rest differing.
    static func someMatching(_ matching: Int, of total: Int) -> [MatchBreakdown.Criterion] {
        (0..<total).map { index in
            let match: MatchBreakdown.Match = index < matching ? .matches : .differs
            return .init(id: "criterion-\(index)", title: Text(verbatim: "Criterion"), match: match)
        }
    }

    /// "1 of 9 match" read with the verb for several in English, Hindi, Tamil and Telugu: the count of a total was one
    /// string for every count.
    @Test(
        "The count of what matches takes each language's form for one and for several, its numbers in its order",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            ("en", "1 of 9 matches", "5 of 9 match"),
            ("hi", "9 में से 1 मेल खाता है", "9 में से 5 मेल खाते हैं"),
            ("ta", "9-இல் 1 பொருந்துகிறது", "9-இல் 5 பொருந்துகின்றன"),
            ("te", "9 లో 1 సరిపోలింది", "9 లో 5 సరిపోలాయి")
        ]
    )
    func countOfTotal(language: String, one: String, several: String) throws {
        let locale = try #require(BuiltStrings.languages[language])
        #expect(BuiltStrings.string(Look.countWords(Look.Counts(matching: 1, total: 9)), in: locale) == one)
        #expect(BuiltStrings.string(Look.countWords(Look.Counts(matching: 5, total: 9)), in: locale) == several)
    }

    @Test(
        "The count, \"7 of 9 match\", is drawn in the script's own digits, inside a narrow phone at the largest size",
        arguments: ScriptSample.all
    )
    func countDigits(sample: ScriptSample) throws {
        try ComponentScripts.expectNativeDigits(
            MatchBreakdown(Text(verbatim: sample.label), criteria: Self.someMatching(7, of: 9)),
            sample: sample,
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
