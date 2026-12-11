import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CodeFieldTests {
    @Test("It keeps only the code's characters, up to its length: a pasted code with spaces or a dash fills it")
    func accepted() {
        #expect(CodeFieldLook.accepted("123 456", length: 6, characters: .digits) == "123456")
        #expect(CodeFieldLook.accepted("12-34-56-78", length: 6, characters: .digits) == "123456")
        #expect(CodeFieldLook.accepted("a1b2", length: 6, characters: .digits) == "12")
        #expect(CodeFieldLook.accepted("ab-12", length: 4, characters: .alphanumeric) == "AB12")
        #expect(CodeFieldLook.accepted("१२३", length: 6, characters: .digits) == "१२३", "Devanagari digits are digits")
        #expect(CodeFieldLook.accepted("½", length: 6, characters: .digits).isEmpty, "a fraction isn't a digit")
    }

    @Test("The next box is where the next character goes, and the last once the code is full")
    func nextIndex() {
        #expect(CodeFieldLook.nextIndex(typedCount: 0, length: 6) == 0)
        #expect(CodeFieldLook.nextIndex(typedCount: 4, length: 6) == 4)
        #expect(CodeFieldLook.nextIndex(typedCount: 6, length: 6) == 5)
    }

    @Test("Boxes too wide for one row wrap onto two, then three, rows")
    func rows() {
        #expect(CodeFieldLook.boxesPerRow(length: 6) == [6, 3, 2])
        #expect(CodeFieldLook.boxesPerRow(length: 4) == [4, 2])
        #expect(CodeFieldLook.boxesPerRow(length: 1) == [1])
    }

    @Test("Typing writes how many characters, a paste writes that several came at once, and a full code completes")
    func changes() {
        #expect(CodeFieldLook.changes(from: "", to: "4", length: 6) == [.filled(1)])
        #expect(CodeFieldLook.changes(from: "4", to: "482193", length: 6) == [.filled(6), .pasted, .completed])
        #expect(CodeFieldLook.changes(from: "48219", to: "482193", length: 6) == [.filled(6), .completed])
        #expect(CodeFieldLook.changes(from: "482193", to: "48219", length: 6) == [.filled(5)])
        #expect(CodeFieldLook.changes(from: "48", to: "48", length: 6).isEmpty)
    }

    @Test("VoiceOver reads a text field called \"Code\", how much is typed as its value, never the characters")
    func spokenWords() {
        let english = Locale(identifier: "en_IN")
        let field = CodeFieldLook.accessibility(label: nil, typedCount: 4, length: 6, locale: english)
        #expect(field.englishLabel == "Code")
        #expect(field.englishValue == "4 of 6")
        #expect(field.inputLabels.map(\.english) == ["Code"], "Voice Control answers to its name")
        let named = CodeFieldLook.accessibility(label: Text(verbatim: "PIN"), typedCount: 0, length: 4, locale: english)
        #expect(named.spokenGivenLabel == "PIN")
        #expect(named.englishValue == "0 of 4")
    }

    @Test(
        "How much is typed reads in each language's form for one and for several",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 of 6", five: "5 of 6"),
            PluralWordsTests.Reading(language: "hi", one: "1, कुल 6", five: "5, कुल 6"),
            PluralWordsTests.Reading(language: "ta", one: "1, மொத்தம் 6", five: "5, மொத்தம் 6"),
            PluralWordsTests.Reading(language: "te", one: "1, మొత్తం 6", five: "5, మొత్తం 6")
        ]
    )
    func progressPlural(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(CodeFieldLook.progressWords(1, of: 6, locale: locale), in: locale) == reading.one)
        #expect(BuiltStrings.string(CodeFieldLook.progressWords(5, of: 6, locale: locale), in: locale) == reading.five)
    }

    @Test("Marked invalid, it writes a warning and VoiceOver announces that the code wasn't accepted")
    func invalidIsAnnounced() {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        func field(isInvalid: Bool) -> some View {
            CodeField(code: .constant("482193"), isInvalid: isInvalid)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        }
        let stage = Stage(field(isInvalid: false))
        stage.show(field(isInvalid: true))
        #expect(heard.words == ["Code not accepted"])
        #expect(log.written == [LogCoverageTests.Written(.warning, "invalid")])
    }

    @Test(
        "The boxes run left to right in every theme, whatever the layout direction",
        arguments: Theme.Family.allCases
    )
    func leftToRight(family: Theme.Family) throws {
        let field = CodeField(code: .constant("12"), length: 4)
        let leftToRight = try MoleculeDirection.draw(field, in: family, direction: .leftToRight)
        let rightToLeft = try MoleculeDirection.draw(field, in: family, direction: .rightToLeft)
        #expect(leftToRight.width == rightToLeft.width && leftToRight.height == rightToLeft.height)
        let differing = (0..<leftToRight.height).flatMap { row in
            (0..<leftToRight.width).filter { column in
                leftToRight.colour(column: column, row: row) != rightToLeft.colour(column: column, row: row)
            }
        }
        #expect(differing.isEmpty, "\(family): \(differing.count) pixels differ")
    }

    @Test(
        "Six boxes stay inside a narrow phone at every text size, wrapping where they must",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func fitsNarrowPhone(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try MoleculeScripts.expectInside(
            CodeField(code: .constant("1234")),
            textSize: textSize,
            locale: sample.nativeDigits,
            width: MoleculeScripts.narrowWidth
        )
    }
}
