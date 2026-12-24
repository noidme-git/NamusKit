import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The templates' one summary of what to fix: when it shows, its lines, the field a refused try takes people to, and
/// its words, as a ``FormTemplate`` and a ``StepFlowTemplate`` both draw it.
@MainActor
struct TemplateProblemsTests {
    static func problem(_ field: FormHostField, _ reason: ValidationMessage.Reason) -> FormProblem<FormHostField> {
        FormProblem(
            field,
            name: Text(verbatim: Written.appText),
            ValidationMessage(Written.appText, reason: reason)
        )
    }

    @Test("The summary of problems shows once people tried, while fields are still in error")
    func summaryShows() {
        #expect(!TemplateProblemsLook.shows(TemplateProblemTries(), fieldCount: 2))
        #expect(TemplateProblemsLook.shows(TemplateProblemTries(hasTried: true), fieldCount: 2))
        #expect(!TemplateProblemsLook.shows(TemplateProblemTries(hasTried: true), fieldCount: 0))
    }

    @Test("A refused try shows the summary and counts; a clear hides it until the next, and the count goes on")
    func tries() {
        var tries = TemplateProblemTries()
        tries.refuse()
        #expect(tries == TemplateProblemTries(hasTried: true, refusals: 1))
        tries.clear()
        #expect(tries == TemplateProblemTries(hasTried: false, refusals: 1))
        tries.refuse()
        #expect(tries == TemplateProblemTries(hasTried: true, refusals: 2), "so VoiceOver moves to it again")
    }

    @Test("The summary has a line for each field in error, with its first problem, in the app's order")
    func summaryLines() {
        let problems = [Self.problem(.phone, .missing), Self.problem(.name, .tooShort), Self.problem(.phone, .format)]
        let lines = TemplateProblemsLook.lines(problems)
        #expect(lines.map(\.field) == [.phone, .name])
        #expect(lines.map(\.message.reason) == [.missing, .tooShort])
        // The heading counts the lines.
        #expect(TemplateProblemsLook.fieldCount(of: problems) == lines.count)
    }

    @Test("A refused try takes people to the first field in the summary's order; with none, nowhere")
    func firstField() {
        let problems = [Self.problem(.phone, .missing), Self.problem(.name, .tooShort), Self.problem(.phone, .format)]
        #expect(TemplateProblemsLook.firstField(of: problems) == .phone)
        #expect(TemplateProblemsLook.firstField(of: [FormProblem<FormHostField>]()) == nil)
    }

    @Test("A line of the summary says the field's name, then what's wrong with it")
    func lineNamesItsField() throws {
        let problem = FormProblem(
            FormHostField.email,
            name: ComponentDirection.probe(ComponentDirection.red),
            ValidationMessage(ComponentDirection.probe(ComponentDirection.blue, squares: 5))
        )
        let pixels = try ComponentDirection.draw(
            TemplateProblemsLook.lineWords(problem),
            in: .solid,
            direction: .leftToRight
        )
        let name = try #require(pixels.centreColumn(of: ComponentDirection.red))
        let message = try #require(pixels.centreColumn(of: ComponentDirection.blue))
        #expect(name < message)
    }

    @Test("The summary's words are keyed to the form, which said them first")
    func words() {
        #expect(TemplateProblemsLook.headingWords(2).key == "form-template.problems %lld")
    }

    @Test(
        "The summary's heading counts the fields to fix, for one and for five, in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 field to fix", five: "5 fields to fix"),
            PluralWordsTests.Reading(language: "hi", one: "ठीक करने के लिए 1 फ़ील्ड", five: "ठीक करने के लिए 5 फ़ील्ड"),
            PluralWordsTests.Reading(language: "ta", one: "சரிசெய்ய 1 புலம்", five: "சரிசெய்ய 5 புலங்கள்"),
            PluralWordsTests.Reading(
                language: "te", one: "సరిచేయాల్సిన 1 ఫీల్డ్", five: "సరిచేయాల్సిన 5 ఫీల్డ్\u{200C}లు"
            )
        ]
    )
    func headingWords(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(TemplateProblemsLook.headingWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(TemplateProblemsLook.headingWords(5), in: locale) == reading.five)
    }
}
