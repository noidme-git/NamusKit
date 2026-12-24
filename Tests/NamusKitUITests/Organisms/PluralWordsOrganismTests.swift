import Foundation
import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// The organisms' words that hold a count, resolved from the compiled catalog in each language it ships: a tag list's
/// count in common takes the language's form for one and for several, and a position among a total keeps its numbers
/// in the order each language reads them. See ``PluralWordsTests`` for the atoms and ``PluralWordsMoleculeTests``
/// for the molecules.
@MainActor
struct PluralWordsOrganismTests {
    /// A position among a total, as each language reads it.
    struct Position: CustomTestStringConvertible, Sendable {
        let language: String
        /// The words for the second of five.
        let secondOfFive: String
        /// The words for the second step of four, the current one.
        let currentStep: String
        var testDescription: String { language }
    }

    @Test(
        "A tag list with one tag in common and with five reads in each language's form for that count",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 in common", five: "5 in common"),
            PluralWordsTests.Reading(language: "hi", one: "1 साझा है", five: "5 साझा हैं"),
            PluralWordsTests.Reading(language: "ta", one: "1 பொதுவானது", five: "5 பொதுவானவை"),
            PluralWordsTests.Reading(language: "te", one: "1 ఉమ్మడిగా ఉంది", five: "5 ఉమ్మడిగా ఉన్నాయి")
        ]
    )
    func inCommon(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        let one = TagListLook.accessibility(highlightedCount: 1).value
        let five = TagListLook.accessibility(highlightedCount: 5).value
        #expect(one?.string(in: locale) == reading.one)
        #expect(five?.string(in: locale) == reading.five)
    }

    @Test(
        "A rating's, a page's and a step's position reads its numbers in the order each language puts them",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Position(language: "en", secondOfFive: "2 of 5", currentStep: "Step 2 of 4, current"),
            Position(language: "hi", secondOfFive: "5 में से 2", currentStep: "4 में से चरण 2, वर्तमान"),
            Position(language: "ta", secondOfFive: "5-இல் 2", currentStep: "4-இல் படி 2, தற்போதையது"),
            Position(language: "te", secondOfFive: "5 లో 2", currentStep: "4 లో దశ 2, ప్రస్తుతం")
        ]
    )
    func position(reading: Position) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(RatingPickerLook.value(rating: 2, maximum: 5).string(in: locale) == reading.secondOfFive)
        #expect(PageIndicatorLook.accessibility(page: 1, count: 5).value?.string(in: locale) == reading.secondOfFive)
        #expect(BuiltStrings.string(StepProgressLook.place(2, of: 4, status: .current), in: locale)
            == reading.currentStep)
    }
}
