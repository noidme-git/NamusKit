import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The form template: Return moving from field to field, a save refused while fields have problems and run once
/// otherwise, in a task of its own, from start to end, its outcome written, leaving with unsaved changes asked first,
/// and the summary's lines and words.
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
        let state = HeldValue(FormSaveState())
        let saves = HeldValue(0)
        let start = FormTemplateLook.save(state.binding, problemCount: 2, events: events, save: { saves.value += 1 })
        #expect(start == .refused)
        #expect(state.value == FormSaveState(triedToSave: true, refusals: 1))
        #expect(saves.value == 0)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.warning, "validationFailed fieldCount=2")
        ])
        #expect(sink.entries.map(\.category) == Array(repeating: FormTemplateEvents.category, count: 2))
    }

    @Test("Each refused Save is counted, so VoiceOver moves to the summary after the second as after the first")
    func everyRefusalCounts() {
        let events = FormTemplateEvents(log: Log(category: "app", sink: InMemoryLogSink(), minimumLevel: .debug))
        let state = HeldValue(FormSaveState())
        FormTemplateLook.save(state.binding, problemCount: 2, events: events, save: {})
        FormTemplateLook.save(state.binding, problemCount: 1, events: events, save: {})
        #expect(state.value == FormSaveState(triedToSave: true, refusals: 2))
    }

    @Test("Save with no problems starts the app's save at once, saving until it ends; a tap meanwhile does nothing")
    func saveStarts() async {
        let sink = InMemoryLogSink()
        let events = FormTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let state = HeldValue(FormSaveState(hasFailed: true))
        let gate = LoadGate()
        let start = FormTemplateLook.save(state.binding, problemCount: 0, events: events, save: { await gate.load() })
        // Started before the test waits for anything, with the failure shown before cleared.
        #expect(gate.started == 1)
        #expect(state.value == FormSaveState(isSaving: true))
        #expect(FormTemplateLook.save(state.binding, problemCount: 0, events: events, save: {}) == .ignored)
        #expect(FormTemplateLook.save(state.binding, problemCount: 3, events: events, save: {}) == .ignored)
        gate.open()
        await Self.end(of: start)
        #expect(gate.started == 1)
        #expect(gate.finished == 1)
        #expect(state.value == FormSaveState())
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.info, "saved")
        ])
    }

    @Test("A save that works hides the summary; one that throws shows its failure; each written, a cancelled one not")
    func saveOutcome() async {
        let sink = InMemoryLogSink()
        let events = FormTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let state = HeldValue(FormSaveState(triedToSave: true, refusals: 1))
        await Self.end(of: FormTemplateLook.save(state.binding, problemCount: 0, events: events, save: {}))
        #expect(state.value == FormSaveState(refusals: 1))
        state.value.triedToSave = true
        await Self.end(of: FormTemplateLook.save(state.binding, problemCount: 0, events: events) {
            throw FormSaveFailure.offline
        })
        #expect(state.value == FormSaveState(triedToSave: true, refusals: 1, hasFailed: true))
        await Self.end(of: FormTemplateLook.save(state.binding, problemCount: 0, events: events) {
            throw CancellationError()
        })
        #expect(state.value == FormSaveState(triedToSave: true, refusals: 1))
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.info, "saved"),
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.error, "saveFailed error=FormSaveFailure.offline"),
            LogCoverageTests.Written(.info, "saveTapped")
        ])
    }

    @Test("Drawn, Save runs the app's save to its end: the bar waits, and the form going doesn't cut it short")
    func saveOutlivesTheForm() async throws {
        let sink = InMemoryLogSink()
        let kept = KeptFormProxy()
        let gate = LoadGate()
        func form(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                FormHost(problems: [], kept: kept) { await gate.load() }
                    .frame(width: 390, height: 640)
            }
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(form())
        try #require(kept.proxy).save()
        stage.show(form())
        #expect(gate.started == 1)
        #expect(kept.proxy?.isSaving == true)
        kept.proxy?.save()
        #expect(gate.started == 1)
        // The form goes while the app saves, pushed under another screen or dismissed.
        stage.show(form(isShown: false))
        gate.open()
        await settle()
        #expect(gate.finished == 1)
        #expect(gate.cancelled == 0)
        let written = sink.entries.filter { $0.category == FormTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.info, "saveTapped"),
            LogCoverageTests.Written(.notice, "disappeared"),
            LogCoverageTests.Written(.info, "saved")
        ])
    }

    @Test("Drawn, a save that works hides the summary of what to fix until people try to save again")
    func savedHidesTheSummary() {
        let kept = KeptFormProxy()
        let read = KeptAccessibility()
        func form(_ problems: [FormHostField]) -> some View {
            FormHost(problems: problems, kept: kept)
                .frame(width: 390, height: 640)
                .overlayPreferenceValue(AppliedAccessibility.self) { applied in
                    read.keep(applied)
                }
        }
        let stage = Stage(form([.name]))
        // The section's header is a heading; once Save is refused, the summary's heading too.
        let sectionHeadings = read.headingCount
        kept.proxy?.save()
        stage.show(form([.name]))
        #expect(read.headingCount == sectionHeadings + 1)
        // Fixed and saved; then a field in error again, as people edit on, before they try to save.
        stage.show(form([]))
        kept.proxy?.save()
        stage.show(form([.phone]))
        #expect(read.headingCount == sectionHeadings)
    }

    @Test("A presented form can't be swiped away while it has unsaved changes or a save runs")
    func holdsTheSheet() {
        #expect(FormTemplateLook.holdsSheet(hasChanges: true, isSaving: false))
        #expect(FormTemplateLook.holdsSheet(hasChanges: false, isSaving: true))
        #expect(!FormTemplateLook.holdsSheet(hasChanges: false, isSaving: false))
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
        func problem(_ field: FormHostField, _ reason: ValidationMessage.Reason) -> FormProblem<FormHostField> {
            FormProblem(
                field,
                name: Text(verbatim: LogCoverageTests.appText),
                ValidationMessage(LogCoverageTests.appText, reason: reason)
            )
        }
        let problems = [problem(.phone, .missing), problem(.name, .tooShort), problem(.phone, .format)]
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

    @Test("A line of the summary says the field's name, then what's wrong with it")
    func lineNamesItsField() throws {
        let problem = FormProblem(
            FormHostField.email,
            name: ComponentDirection.probe(ComponentDirection.red),
            ValidationMessage(ComponentDirection.probe(ComponentDirection.blue, squares: 5))
        )
        let pixels = try ComponentDirection.draw(
            FormTemplateLook.lineWords(problem),
            in: .solid,
            direction: .leftToRight
        )
        let name = try #require(pixels.centreColumn(of: ComponentDirection.red))
        let message = try #require(pixels.centreColumn(of: ComponentDirection.blue))
        #expect(name < message)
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

    /// Waits for the app's save that `start` started to end; where Save didn't start one, records why.
    private static func end(of start: FormTemplateLook.SaveStart) async {
        guard case .started(let save) = start else {
            Issue.record("Save didn't start: \(start)")
            return
        }
        await save.value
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

/// A form of three fields, as an app's screen holds one, with the fields `problems` names in error, each named in the
/// app's words, and the app's `save`.
struct FormHost: View {
    let problems: [FormHostField]
    let kept: KeptFormProxy
    var save: @MainActor () async throws -> Void = {}

    @FocusState private var focus: FormHostField?
    @State private var name = LogCoverageTests.appText

    var body: some View {
        FormTemplate(
            focus: $focus,
            fields: [.name, .email, .phone],
            problems: problems.map { field in
                FormProblem(
                    field,
                    name: Text(verbatim: LogCoverageTests.appText),
                    ValidationMessage(LogCoverageTests.appText, reason: .missing)
                )
            },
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
        } save: {
            try await save()
        }
    }
}

/// Where a test keeps what a drawn view applied through `viewAccessibility(_:)` the last time it was drawn, as the
/// view's state stands then.
@MainActor
final class KeptAccessibility {
    /// What the view applied, inner views first.
    private(set) var applied: [ViewAccessibility] = []

    /// How many headings the view drew.
    var headingCount: Int {
        applied.filter { $0.traits.contains(.isHeader) }.count
    }

    /// Keeps `applied`, and returns nothing to draw.
    func keep(_ applied: [ViewAccessibility]) -> Color {
        self.applied = applied
        return .clear
    }
}
