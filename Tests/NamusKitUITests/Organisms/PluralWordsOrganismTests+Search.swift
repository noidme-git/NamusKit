import Foundation
import Testing
@testable import NamusKitUI

extension PluralWordsOrganismTests {
    /// How many rows a completion list shows, as each language reads it.
    struct Suggestions: CustomTestStringConvertible, Sendable {
        let language: String
        /// One row.
        let one: String
        /// Three rows.
        let three: String
        var testDescription: String { language }
    }

    @Test(
        "A completion list's count reads in each language's form for one suggestion and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Suggestions(language: "en", one: "1 suggestion", three: "3 suggestions"),
            Suggestions(language: "hi", one: "1 सुझाव", three: "3 सुझाव"),
            Suggestions(language: "ta", one: "1 பரிந்துரை", three: "3 பரிந்துரைகள்"),
            Suggestions(language: "te", one: "1 సూచన", three: "3 సూచనలు")
        ]
    )
    func completionListCount(reading: Suggestions) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(CompletionListLook.countWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(CompletionListLook.countWords(3), in: locale) == reading.three)
    }
}
