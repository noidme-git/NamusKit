import Foundation
import Testing
@testable import NamusKitUI

extension PluralWordsOrganismTests {
    /// An allowance's last week counts the days to its renewal, "Renews in 5 days": the word held one form for every
    /// count until the catalogue gave it the language's form for one and for several, so one day read "1 days".
    @Test(
        "An allowance's days to its renewal, for one day and for five, read in each language's form for that count",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "Renews in 1 day", five: "Renews in 5 days"),
            PluralWordsTests.Reading(language: "hi", one: "रिन्यू होने में 1 दिन", five: "रिन्यू होने में 5 दिन"),
            PluralWordsTests.Reading(
                language: "ta",
                one: "புதுப்பிக்க இன்னும் 1 நாள்",
                five: "புதுப்பிக்க இன்னும் 5 நாட்கள்"
            ),
            PluralWordsTests.Reading(
                language: "te",
                one: "రెన్యూ కావడానికి ఇంకా 1 రోజు",
                five: "రెన్యూ కావడానికి ఇంకా 5 రోజులు"
            )
        ]
    )
    func renewalDays(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(QuotaMeterLook.renewsInDaysWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(QuotaMeterLook.renewsInDaysWords(5), in: locale) == reading.five)
    }
}
