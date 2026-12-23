import NamusKitCore
import SwiftUI

/// What a checked field does as a person submits a value, how a check ends, how each answer is told and drawn, and what
/// VoiceOver hears of its button.
///
/// Pure value code but ``submit(_:validate:events:locale:announcer:)``, ``run(_:value:events:)``,
/// ``heldAnswer(_:value:events:)`` and ``tell(_:failureWords:locale:announcer:)``, which write to the log and announce.
/// None writes the value.
enum CheckedFieldLook {
    /// What VoiceOver's activation of the field's button asks for, as a tap does.
    enum Action: Hashable, Sendable {
        /// Check the value typed.
        case check
    }

    /// What submitting a value starts.
    enum Start {
        /// Nothing: no value typed, or a check already runs.
        case nothing
        /// The app's rule refused the value at once, with no check.
        case refused(CheckedFieldAnswer)
        /// A check of the value, less spaces at either end.
        case checking(String)
    }

    /// How a check ended.
    enum Ending: Sendable {
        /// The app answered, or its check threw.
        case answered(CheckedFieldAnswer)
        /// The app's work on the value went through, and the app holds its answer apart: the field takes it as it next
        /// draws.
        case held(String)
        /// The app cancelled its own check (``AwaitedWork/wasCancelled(_:)``): no answer, and nothing to tell.
        case cancelled
    }

    /// What refused a value, as the log writes it.
    enum Refuser: CaseIterable {
        /// The app's rule, before any check.
        case rule
        /// The app's check.
        case check
    }

    /// An answer's line under the field: its words, whether it says the value was taken, and what VoiceOver reads.
    struct Line {
        /// The words shown.
        let words: Text
        /// Whether the app took the value.
        let isSuccess: Bool
        /// One element, read by the words alone.
        let accessibility: ViewAccessibility

        /// The tone of the symbol and the words: success for a value taken, else danger.
        var tone: Tone {
            isSuccess ? .success : .danger
        }

        /// The symbol before the words: a check for a value taken, else a warning.
        var symbol: String {
            isSuccess ? CheckedFieldLook.acceptedSymbol : CheckedFieldLook.refusedSymbol
        }

        /// The app's `words` for a value it took, read by the words alone.
        static func accepted(_ words: Text) -> Line {
            Line(words: words, isSuccess: true, accessibility: .reading(.given(words)))
        }
    }

    /// The symbol before the app's line for a value it takes.
    static let acceptedSymbol = "checkmark.circle"
    /// The symbol before a refusal or a failure.
    static let refusedSymbol = "exclamationmark.circle"

    /// `value` without the spaces and new lines around it.
    static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What submitting `text`, as typed, starts while no check runs: nothing with no value; where the app's `validate`
    /// refuses the value, that refusal, written with its reason; else a check, written and announced in `locale`
    /// through `announcer` as in progress.
    @MainActor
    static func submit(
        _ text: String,
        validate: (String) -> ValidationMessage?,
        events: CheckedFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) -> Start {
        let value = trimmed(text)
        guard !value.isEmpty else { return .nothing }
        events.submitted()
        if let refusal = validate(value) {
            events.rejected(refusal.reason, by: .rule)
            return .refused(CheckedFieldAnswer(value: value, kind: .rejected(refusal)))
        }
        InProgressAnnouncement.announce(in: locale, through: announcer)
        return .checking(value)
    }

    /// Runs the app's `check` of `value` and writes how it ended to `events`: a value taken, one refused, with its
    /// reason, or a check that threw, with the error. A check that gives no outcome, the work of a field whose answer
    /// the app holds, ends held and writes nothing yet (``heldAnswer(_:value:events:)``). A check the app cancelled is
    /// neither written nor answered, however it reports it (``AwaitedWork/wasCancelled(_:)``).
    @MainActor
    static func run(
        _ check: @MainActor (String) async throws -> CheckedField.Outcome?,
        value: String,
        events: CheckedFieldEvents
    ) async -> Ending {
        do {
            switch try await check(value) {
            case .accepted(let line)?:
                events.accepted()
                return .answered(CheckedFieldAnswer(value: value, kind: .accepted(line)))
            case .rejected(let message)?:
                events.rejected(message.reason, by: .check)
                return .answered(CheckedFieldAnswer(value: value, kind: .rejected(message)))
            case nil:
                return .held(value)
            }
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
            events.failed(error)
            return .answered(CheckedFieldAnswer(value: value, kind: .failed))
        }
    }

    /// The answer for `value` once the app's work on it went through, from the refusal the app holds, and written to
    /// `events` as a check's answer is: `refusal` at warning with its reason, or with none, the value taken.
    static func heldAnswer(
        _ refusal: ValidationMessage?,
        value: String,
        events: CheckedFieldEvents
    ) -> CheckedFieldAnswer {
        guard let refusal else {
            events.accepted()
            return CheckedFieldAnswer(value: value, kind: .accepted(nil))
        }
        events.rejected(refusal.reason, by: .check)
        return CheckedFieldAnswer(value: value, kind: .rejected(refusal))
    }

    /// Tells `answer` as it comes: announces in `locale`, through `announcer`, a refusal in words the kit can read back
    /// and a failure in `failureWords`. Returns whether VoiceOver should move to the answer's line instead, as for the
    /// app's line and a refusal in words the kit can't read back; an acceptance with no line tells nothing.
    @MainActor
    static func tell(
        _ answer: CheckedFieldAnswer,
        failureWords: LocalizedStringResource,
        locale: Locale,
        announcer: Announcer
    ) -> Bool {
        switch answer.kind {
        case .accepted(let line):
            return line != nil
        case .rejected(let message):
            guard let spoken = message.spoken else { return true }
            announcer.announce(spoken.resolved(in: locale))
            return false
        case .failed:
            announcer.announce(SpokenTitle.resource(failureWords).resolved(in: locale))
            return false
        }
    }

    /// Whether the field shows `answer` as a problem, with danger's edge: a refusal or a failure.
    static func isInvalid(_ answer: CheckedFieldAnswer?) -> Bool {
        switch answer?.kind {
        case .rejected?, .failed?: true
        case .accepted?, nil: false
        }
    }

    /// The line `answer` shows under the field: the app's line for a value taken, none where it gave none; the reason
    /// for a value refused; `failureWords` for a check that threw.
    static func line(for answer: CheckedFieldAnswer, failureWords: LocalizedStringResource) -> Line? {
        switch answer.kind {
        case .accepted(let words?):
            .accepted(words)
        case .accepted(nil):
            nil
        case .rejected(let message):
            Line(words: message.text, isSuccess: false, accessibility: .reading(.given(message.text)))
        case .failed:
            Line(words: Text(failureWords), isSuccess: false, accessibility: .reading(.kit(failureWords)))
        }
    }

    /// What VoiceOver hears of the field's button: its title, as the system reads a button, with "In progress" as its
    /// value while the app checks. Activating it checks, as a tap does.
    static func actionAccessibility(isChecking: Bool) -> ViewAccessibility {
        ViewAccessibility(
            value: isChecking ? InProgressAnnouncement.value : nil,
            activation: ViewAccessibility.ActionValue(Action.check)
        )
    }
}

/// The app's answer for a value: the value, less spaces at either end, and what the app said of it.
struct CheckedFieldAnswer: Sendable {
    /// What the app said of a value.
    enum Kind: Sendable {
        /// The app took it, with its line, or none.
        case accepted(Text?)
        /// The app refused it, by its rule or its check.
        case rejected(ValidationMessage)
        /// The app's check threw.
        case failed
    }

    /// The value answered.
    let value: String
    /// What the app said of it.
    let kind: Kind
}

/// Where a checked field is, from what a person submits, the checks that end and the answer the app holds: the one
/// owner of the view's state, so each rule is a step a test takes as the view does.
///
/// Pure value code: the view writes, announces and plays what each step says, through ``CheckedFieldLook``.
struct CheckedFieldProgress {
    /// The value the app is checking; nil while no check runs.
    private(set) var checking: String?
    /// The last answer; nil before one, or once the app holds none.
    private(set) var last: CheckedFieldAnswer?
    /// How many values a person submitted were refused: each plays the theme's warning haptic.
    private(set) var refusals = 0
    /// How many answers came to tell: each is told once, even the same as the last.
    private(set) var answers = 0
    /// The value whose work went through, waiting for the answer the app holds for it; nil while none waits.
    private(set) var awaitingHeld: String?

    /// Takes what a submit started: a refusal is the answer at once, a check runs, and nothing changes nothing.
    mutating func begin(_ start: CheckedFieldLook.Start) {
        switch start {
        case .nothing:
            return
        case .refused(let answer):
            give(answer)
        case .checking(let value):
            checking = value
        }
    }

    /// Ends the check as `ending` says: an answer is given; work that went through waits for the answer the app holds;
    /// one the app cancelled ends with none.
    mutating func end(_ ending: CheckedFieldLook.Ending) {
        checking = nil
        switch ending {
        case .answered(let answer):
            give(answer)
        case .held(let value):
            awaitingHeld = value
        case .cancelled:
            return
        }
    }

    /// Gives `answer`, the one the app holds for the value whose work went through, as a check's answer is.
    mutating func endHeld(_ answer: CheckedFieldAnswer) {
        awaitingHeld = nil
        give(answer)
    }

    /// Shows the refusal the app holds as it changes outside a check, `answer`, or with none, no answer: told where
    /// `tells`, as the app changes it, and as the field appears with it only where it's news; never played, as no
    /// person submitted it.
    mutating func show(_ answer: CheckedFieldAnswer?, tells: Bool) {
        last = answer
        if tells, answer != nil {
            answers += 1
        }
    }

    /// The answer the field shows while it holds `text`: the last, while no check runs nor waits for the answer the
    /// app holds, and `text`, less spaces at either end, is the value it answers; none otherwise, so editing the value
    /// takes it away.
    func answer(for text: String) -> CheckedFieldAnswer? {
        guard checking == nil, awaitingHeld == nil, let last, last.value == CheckedFieldLook.trimmed(text) else {
            return nil
        }
        return last
    }

    /// Gives `answer` to what a person submitted: it's the last, and it counts, as a refusal too where it is one.
    private mutating func give(_ answer: CheckedFieldAnswer) {
        last = answer
        answers += 1
        if case .rejected = answer.kind {
            refusals += 1
        }
    }
}

/// What a checked field writes to the log, under "ui.checked-field": a person submitting a value, the app taking it,
/// refusing it, with the kind of problem and what refused it, and a check that threw. Never the value, the app's
/// words or the value's length.
struct CheckedFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.checked-field"

    /// Events written to `log`, under the field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person submitted a value, with the button or Return.
    func submitted() {
        log.info("submitted")
    }

    /// The app took the value.
    func accepted() {
        log.info("accepted")
    }

    /// The app refused the value for `reason`, by `refuser`: its rule or its check.
    func rejected(_ reason: ValidationMessage.Reason, by refuser: CheckedFieldLook.Refuser) {
        log.warning("rejected reason=\(name: reason) by=\(name: refuser)")
    }

    /// The app's check threw `error`.
    func failed(_ error: any Error) {
        log.error("failed error=\(error)")
    }
}
