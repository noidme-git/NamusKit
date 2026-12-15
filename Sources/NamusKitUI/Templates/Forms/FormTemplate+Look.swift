import NamusKitCore
import SwiftUI

/// A form's rules: where Return goes, whether Save saves, how a save ends, whether leaving asks, when the summary
/// shows, and the form's words. Pure value code, apart from the events it's handed to write through.
enum FormTemplateLook {
    /// What a tap on Save does.
    enum SaveStart: Hashable, Sendable {
        /// Nothing: a save is already running.
        case ignored
        /// It doesn't save: fields are in error, so the form shows what to fix.
        case refused
        /// It starts the app's save.
        case started
    }

    /// What Cancel does.
    enum Leaving: Hashable, Sendable {
        /// It asks first: Discard Changes or Keep Editing.
        case asks
        /// It leaves at once.
        case leaves
    }

    /// The places in a form the template scrolls to, apart from the app's fields.
    enum Anchor: Hashable, Sendable {
        /// The top, where a failed save's banner shows.
        case top
    }

    /// The summary's heading: a heading, so VoiceOver can move straight to it.
    static let summaryHeading = ViewAccessibility(traits: .isHeader)

    /// The field Return moves to from `field`: the next in `fields`; nil, which ends typing, from the last, from a
    /// field the form doesn't list, or from none.
    static func next<Field: Hashable>(after field: Field?, in fields: [Field]) -> Field? {
        guard let field, let index = fields.firstIndex(of: field), index + 1 < fields.count else { return nil }
        return fields[index + 1]
    }

    /// The summary's lines: one for each field in error, with its first problem, in the order of `problems`. Each
    /// line is known by its field, so a line keeps its place, and VoiceOver's focus on it, as other fields are fixed.
    static func summaryLines<Field: Hashable>(_ problems: [FormProblem<Field>]) -> [FormProblem<Field>] {
        var listed = Set<Field>()
        return problems.filter { listed.insert($0.field).inserted }
    }

    /// How many fields `problems` are about, which the summary's heading counts: a field with two problems counts
    /// once.
    static func fieldCount<Field: Hashable>(of problems: [FormProblem<Field>]) -> Int {
        summaryLines(problems).count
    }

    /// What a tap on Save does with `problemCount` fields in error, while a save runs or not, writing to `events`: a
    /// tap while a save runs is ignored and written nowhere; any other is written, and with fields in error so is the
    /// refusal, with how many.
    static func start(problemCount: Int, isSaving: Bool, events: FormTemplateEvents) -> SaveStart {
        guard !isSaving else { return .ignored }
        events.saveTapped()
        guard problemCount == 0 else {
            events.validationFailed(fieldCount: problemCount)
            return .refused
        }
        return .started
    }

    /// Runs the app's `save` and writes how it ended to `events`: saved, or failed with the error's type and case.
    /// A save cancelled, as the form went, writes nothing. Returns whether it failed, so the form says so.
    @MainActor
    static func run(_ save: @MainActor () async throws -> Void, events: FormTemplateEvents) async -> Bool {
        do {
            try await save()
            events.saved()
            return false
        } catch is CancellationError {
            return false
        } catch {
            events.saveFailed(error)
            return true
        }
    }

    /// What Cancel does with unsaved changes or none.
    static func leaving(hasChanges: Bool) -> Leaving {
        hasChanges ? .asks : .leaves
    }

    /// The answer to leaving with unsaved changes, written to `events`: discarding them leaves, through `leave`;
    /// keeping them stays.
    @MainActor
    static func answer(discards: Bool, events: FormTemplateEvents, leave: @MainActor () -> Void) {
        if discards {
            events.discardConfirmed()
            leave()
        } else {
            events.discardCancelled()
        }
    }

    /// Whether the summary of what to fix shows: once people tried to save, while `problemCount` fields are in error.
    static func showsSummary(triedToSave: Bool, problemCount: Int) -> Bool {
        triedToSave && problemCount > 0
    }

    /// "1 field to fix", "5 fields to fix": the summary's heading, for `count` fields in error.
    static func problemsWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "form-template.problems \(count)",
            bundle: #bundle,
            comment: """
                The heading of a list at the top of a form people tried to save, of the fields they still need to \
                fix: how many there are, such as 2 fields to fix.
                """
        )
    }

    /// "Couldn't save. Try again.": the banner at the top of a form whose save failed.
    static var saveFailedWords: LocalizedStringResource {
        LocalizedStringResource(
            "form-template.save-failed",
            defaultValue: "Couldn't save. Try again.",
            bundle: #bundle,
            comment: """
                A message at the top of a form, such as an edit of a profile, when saving it failed: what people \
                typed is kept, and they can save again.
                """
        )
    }

    /// "Discard your changes?": the question before leaving a form with unsaved changes.
    static var discardQuestion: LocalizedStringResource {
        LocalizedStringResource(
            "form-template.discard-question",
            defaultValue: "Discard your changes?",
            bundle: #bundle,
            comment: """
                The question asked when people cancel a form, such as an edit of a profile, before saving what they \
                changed.
                """
        )
    }

    /// "Discard Changes": the answer that leaves a form, throwing away what people changed.
    static var discardWords: LocalizedStringResource {
        LocalizedStringResource(
            "form-template.discard",
            defaultValue: "Discard Changes",
            bundle: #bundle,
            comment: """
                The button that leaves a form without saving and throws away what people changed in it, in the \
                question asked when they cancel.
                """
        )
    }

    /// "Keep Editing": the answer that stays in a form, keeping what people changed.
    static var keepEditingWords: LocalizedStringResource {
        LocalizedStringResource(
            "form-template.keep-editing",
            defaultValue: "Keep Editing",
            bundle: #bundle,
            comment: """
                The button that stays in a form and keeps what people changed, in the question asked when they cancel \
                without saving.
                """
        )
    }
}

/// What a form template writes to the log, under "ui.form-template": the entries every template writes, each tap on
/// Save, a save stopped by fields in error, how a save ended, and the answer to leaving with unsaved changes. Never a
/// field's words, what was typed or an error's description.
struct FormTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.form-template"

    let log: Log

    /// Events written to `log`, under the form template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped Save.
    func saveTapped() {
        log.info("saveTapped")
    }

    /// Save didn't save, as `fieldCount` fields are in error: a warning, so the checks people fail stand out.
    func validationFailed(fieldCount: Int) {
        log.warning("validationFailed fieldCount=\(fieldCount)")
    }

    /// The app's save worked.
    func saved() {
        log.info("saved")
    }

    /// The app's save threw `error`: its type and case, never its description.
    func saveFailed(_ error: any Error) {
        log.error("saveFailed error=\(error)")
    }

    /// A person chose to throw their changes away and leave.
    func discardConfirmed() {
        log.info("discardConfirmed")
    }

    /// A person chose to keep their changes and stay.
    func discardCancelled() {
        log.info("discardCancelled")
    }
}
