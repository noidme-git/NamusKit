import Foundation
import Testing
@testable import NamusKitUI

/// The kit's words that hold a count, resolved from the compiled catalog in each language it ships, for one and for
/// several: Hindi, Tamil and Telugu say one item with other words than several, so each count takes its own form.
@MainActor
struct PluralWordsTests {
    /// What a count-bearing phrase reads, for one and for five, in each language.
    struct Reading: CustomTestStringConvertible, Sendable {
        let language: String
        let one: String
        let five: String
        var testDescription: String { language }
    }

    @Test(
        "A stock with one left and with five left read in each language's form for that count",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Reading(language: "en", one: "Only 1 left", five: "Only 5 left"),
            Reading(language: "hi", one: "केवल 1 बचा है", five: "केवल 5 बचे हैं"),
            Reading(language: "ta", one: "1 மட்டுமே உள்ளது", five: "5 மட்டுமே உள்ளன"),
            Reading(language: "te", one: "1 మాత్రమే మిగిలి ఉంది", five: "5 మాత్రమే మిగిలి ఉన్నాయి")
        ]
    )
    func onlyLeft(reading: Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(StockPhrase.onlyLeft(1).words, in: locale) == reading.one)
        #expect(BuiltStrings.string(StockPhrase.onlyLeft(5).words, in: locale) == reading.five)
    }

    @Test(
        "A badge's count above its maximum, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Reading(language: "en", one: "More than 1", five: "More than 5"),
            Reading(language: "hi", one: "1 से अधिक", five: "5 से अधिक"),
            Reading(language: "ta", one: "1-க்கும் மேல்", five: "5-க்கும் மேல்"),
            Reading(language: "te", one: "1 కంటే ఎక్కువ", five: "5 కంటే ఎక్కువ")
        ]
    )
    func moreThan(reading: Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(Badge(count: 2, maximum: 1).accessibility.label.words?.string(in: locale) == reading.one)
        #expect(Badge(count: 6, maximum: 5).accessibility.label.words?.string(in: locale) == reading.five)
    }

    /// The badge's visible "99+" became a word with a form for one and for several, but nothing read it.
    @Test(
        "A badge's visible count above its maximum, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Reading(language: "en", one: "1+", five: "5+"),
            Reading(language: "hi", one: "1+", five: "5+"),
            Reading(language: "ta", one: "1+", five: "5+"),
            Reading(language: "te", one: "1+", five: "5+")
        ]
    )
    func overflowShown(reading: Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(Badge.overflowWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(Badge.overflowWords(5), in: locale) == reading.five)
    }

    @Test(
        "A discount of one percent and of five percent reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Reading(language: "en", one: "1 percent off", five: "5 percent off"),
            Reading(language: "hi", one: "1 प्रतिशत की छूट", five: "5 प्रतिशत की छूट"),
            Reading(language: "ta", one: "1 சதவீதம் தள்ளுபடி", five: "5 சதவீதம் தள்ளுபடி"),
            Reading(language: "te", one: "1 శాతం తగ్గింపు", five: "5 శాతం తగ్గింపు")
        ]
    )
    func percentOff(reading: Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        let one = Badge(discount: Decimal(string: "0.01")).accessibility.label.words
        let five = Badge(discount: Decimal(string: "0.05")).accessibility.label.words
        #expect(one?.string(in: locale) == reading.one)
        #expect(five?.string(in: locale) == reading.five)
    }

    @Test(
        "A ring with one new item and with five reads in each language's form for that count",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Reading(language: "en", one: "1 new", five: "5 new"),
            Reading(language: "hi", one: "1 नया", five: "5 नए"),
            Reading(language: "ta", one: "1 புதியது", five: "5 புதியவை"),
            Reading(language: "te", one: "1 కొత్తది", five: "5 కొత్తవి")
        ]
    )
    func newItems(reading: Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(SegmentedRingLook.newWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(SegmentedRingLook.newWords(5), in: locale) == reading.five)
    }
}
