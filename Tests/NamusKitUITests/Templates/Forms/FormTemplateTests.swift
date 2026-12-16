import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The form template: Return moving from field to field, a save refused while fields have problems and run once
/// otherwise, its outcome written, leaving with unsaved changes asked first, and the summary's words.
@MainActor
struct FormTemplateTests {
    @Test("Return moves to the next field people type in, and from the last ends typing")
    func returnMovesOn() {
        let fields: [FormHostField] = [.name, .email, .phone]
        #expect(FormTemplateLook.next(after: .name, in: fields) == .email)
        #expect(FormTemplateLook.next(after: .email, in: fields) == .phone)
        #expect(FormTemplateLook.next(after: .phone, in: fields) == nil)
        // A field the form doesn't list, or none, ends typing too.
        #expect(FormTemplateLook.next(after: .notes, in: fields) == nil)
        #expect(FormTemplateLook.next(after: nil, in: fields) == nil)
    }

    @Test("Save with fields in error is written as a tap, then a warning with how many fields, and doesn't save")
    func saveRefused() {
        let sink = InMemoryLogSink()
        let events = FormTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(FormTemplateLook.start(problemCount: 2, isSaving: false, events: events) == .refused)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.warning, "validationFailed fieldCount=2")
        ])
        #expect(sink.entries.map(\.category) == Array(repeating: FormTemplateEvents.category, count: 2))
    }

    @Test("Save with no problems starts saving; another tap while it saves does nothing and writes nothing")
    func saveStarts() {
        let sink = InMemoryLogSink()
        let events = FormTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(FormTemplateLook.start(problemCount: 0, isSaving: false, events: events) == .started)
        #expect(FormTemplateLook.start(problemCount: 0, isSaving: true, events: events) == .ignored)
        #expect(FormTemplateLook.start(problemCount: 3, isSaving: true, events: events) == .ignored)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [LogCoverageTests.Written(.info, "saveTapped")])
    }

    @Test("A save that works is written as saved; one that throws as an error by its type; a cancelled one not at all")
    func saveOutcome() async {
        let sink = InMemoryLogSink()
        let events = FormTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(await FormTemplateLook.run({}, events: events) == false)
        #expect(await FormTemplateLook.run({ throw FormSaveFailure.offline }, events: events) == true)
        #expect(await FormTemplateLook.run({ throw CancellationError() }, events: events) == false)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "saved"),
            LogCoverageTests.Written(.error, "saveFailed error=FormSaveFailure.offline")
        ])
    }

    @Test("Leaving with unsaved changes asks first; leaving without any goes at once")
    func leaving() {
        #expect(FormTemplateLook.leaving(hasChanges: true) == .asks)
        #expect(FormTemplateLook.leaving(hasChanges: false) == .leaves)
    }

    @Test("Discarding the changes is written and leaves; keeping them is written and stays")
    func discardAnswer() {
        let sink = InMemoryLogSink()
        let events = FormTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        var left = 0
        FormTemplateLook.answer(discards: false, events: events) { left += 1 }
        #expect(left == 0)
        FormTemplateLook.answer(discards: true, events: events) { left += 1 }
        #expect(left == 1)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "discardCancelled"),
            LogCoverageTests.Written(.info, "discardConfirmed")
        ])
    }

    @Test("The summary of problems shows once people tried to save, while fields are still in error")
    func summaryShows() {
        #expect(!FormTemplateLook.showsSummary(triedToSave: false, problemCount: 2))
        #expect(FormTemplateLook.showsSummary(triedToSave: true, problemCount: 2))
        #expect(!FormTemplateLook.showsSummary(triedToSave: true, problemCount: 0))
    }

    @Test("The summary has a line for each field in error, with its first problem, in the app's order")
    func summaryLines() {
        let problems = [
            FormProblem(FormHostField.phone, ValidationMessage(LogCoverageTests.appText, reason: .missing)),
            FormProblem(FormHostField.name, ValidationMessage(LogCoverageTests.appText, reason: .tooShort)),
            FormProblem(FormHostField.phone, ValidationMessage(LogCoverageTests.appText, reason: .format))
        ]
        let lines = FormTemplateLook.summaryLines(problems)
        #expect(lines.map(\.field) == [.phone, .name])
        #expect(lines.map(\.message.reason) == [.missing, .tooShort])
        // The heading counts the lines.
        #expect(FormTemplateLook.fieldCount(of: problems) == lines.count)
    }

    @Test("A form drawn under a log writes its phase; Save through the bar's proxy is refused while fields are wrong")
    func drawnSave() throws {
        let sink = InMemoryLogSink()
        let kept = KeptFormProxy()
        _ = Stage(
            FormHost(problems: [.name, .phone], kept: kept)
                .frame(width: 390, height: 640)
                .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        )
        let proxy = try #require(kept.proxy)
        #expect(!proxy.isSaving)
        proxy.save()
        let written = sink.entries.filter { $0.category == FormTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.warning, "validationFailed fieldCount=2")
        ])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("The form's words are the kit's, keyed to the form")
    func words() {
        #expect(FormTemplateLook.discardWords.key == "form-template.discard")
        #expect(FormTemplateLook.keepEditingWords.key == "form-template.keep-editing")
        #expect(FormTemplateLook.discardQuestion.key == "form-template.discard-question")
        #expect(FormTemplateLook.saveFailedWords.key == "form-template.save-failed")
        #expect(FormTemplateLook.problemsWords(2).key == "form-template.problems %lld")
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
    func problemsHeading(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(FormTemplateLook.problemsWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(FormTemplateLook.problemsWords(5), in: locale) == reading.five)
    }
}

/// The fields of the test's form.
enum FormHostField: Hashable, CaseIterable {
    case name, email, phone, notes
}

/// Why the test's save fails: the log writes its type and case.
enum FormSaveFailure: Error {
    case offline
}

/// Where a test keeps the proxy the form's bar was given, to save through it as the bar's button would.
@MainActor
final class KeptFormProxy {
    var proxy: FormProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: FormProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}

/// A form of three fields, as an app's screen holds one, with the fields `problems` names in error.
struct FormHost: View {
    let problems: [FormHostField]
    let kept: KeptFormProxy

    @FocusState private var focus: FormHostField?
    @State private var name = LogCoverageTests.appText

    var body: some View {
        FormTemplate(
            focus: $focus,
            fields: [.name, .email, .phone],
            problems: problems.map { FormProblem($0, ValidationMessage(LogCoverageTests.appText, reason: .missing)) },
            hasChanges: true
        ) {
            Section {
                TextField(text: $name) { Text(verbatim: LogCoverageTests.appText) }
                    .formField(.name, focus: $focus)
            } header: {
                Text(verbatim: LogCoverageTests.appText)
            }
        } bar: { form in
            kept.keep(form)
        } save: {}
    }
}
