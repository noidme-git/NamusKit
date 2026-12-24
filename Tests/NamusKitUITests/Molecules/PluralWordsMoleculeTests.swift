import Foundation
import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// The molecules' words that hold a count, resolved from the compiled catalog in each language it ships, for one and
/// for several: a badge's count above its maximum, read and shown, and a discount. See ``PluralWordsTests`` for the
/// atoms and ``PluralWordsOrganismTests`` for the organisms.
@MainActor
struct PluralWordsMoleculeTests {
    @Test(
        "A badge's count above its maximum, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "More than 1", five: "More than 5"),
            PluralWordsTests.Reading(language: "hi", one: "1 से अधिक", five: "5 से अधिक"),
            PluralWordsTests.Reading(language: "ta", one: "1-க்கும் மேல்", five: "5-க்கும் மேல்"),
            PluralWordsTests.Reading(language: "te", one: "1 కంటే ఎక్కువ", five: "5 కంటే ఎక్కువ")
        ]
    )
    func moreThan(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(Badge(count: 2, maximum: 1).accessibility.label.words?.string(in: locale) == reading.one)
        #expect(Badge(count: 6, maximum: 5).accessibility.label.words?.string(in: locale) == reading.five)
    }

    /// The badge's visible "99+" became a word with a form for one and for several, but nothing read it.
    @Test(
        "A badge's visible count above its maximum, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1+", five: "5+"),
            PluralWordsTests.Reading(language: "hi", one: "1+", five: "5+"),
            PluralWordsTests.Reading(language: "ta", one: "1+", five: "5+"),
            PluralWordsTests.Reading(language: "te", one: "1+", five: "5+")
        ]
    )
    func overflowShown(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(Badge.overflowWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(Badge.overflowWords(5), in: locale) == reading.five)
    }

    @Test(
        "A discount of one percent and of five percent reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 percent off", five: "5 percent off"),
            PluralWordsTests.Reading(language: "hi", one: "1 प्रतिशत की छूट", five: "5 प्रतिशत की छूट"),
            PluralWordsTests.Reading(language: "ta", one: "1 சதவீதம் தள்ளுபடி", five: "5 சதவீதம் தள்ளுபடி"),
            PluralWordsTests.Reading(language: "te", one: "1 శాతం తగ్గింపు", five: "5 శాతం తగ్గింపు")
        ]
    )
    func percentOff(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        let one = Badge(discount: Decimal(string: "0.01")).accessibility.label.words
        let five = Badge(discount: Decimal(string: "0.05")).accessibility.label.words
        #expect(one?.string(in: locale) == reading.one)
        #expect(five?.string(in: locale) == reading.five)
    }
}
