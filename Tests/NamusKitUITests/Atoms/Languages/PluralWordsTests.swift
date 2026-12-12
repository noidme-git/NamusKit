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
        #expect(BuiltStrings.string(KitWords.newCount(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(KitWords.newCount(5), in: locale) == reading.five)
    }
}
