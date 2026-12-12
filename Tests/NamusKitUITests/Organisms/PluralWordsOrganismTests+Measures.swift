import Foundation
import Testing
@testable import NamusKitUI

extension PluralWordsOrganismTests {
    /// How many rows a table has, as each language reads it.
    struct TableRows: CustomTestStringConvertible, Sendable {
        let language: String
        /// One row.
        let one: String
        /// Five rows.
        let five: String
        var testDescription: String { language }
    }

    @Test(
        "A table's rows read in each language's form for one row and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            TableRows(language: "en", one: "1 row", five: "5 rows"),
            TableRows(language: "hi", one: "1 पंक्ति", five: "5 पंक्तियाँ"),
            TableRows(language: "ta", one: "1 வரிசை", five: "5 வரிசைகள்"),
            TableRows(language: "te", one: "1 వరుస", five: "5 వరుసలు")
        ]
    )
    func tableRows(reading: TableRows) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(DataTableLook.rowsWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(DataTableLook.rowsWords(5), in: locale) == reading.five)
    }
}
