import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A field whose value the app checks, such as an account's ID or a referral code: what submitting starts, what a check
/// that ends writes, how each answer is told, which answer shows, what VoiceOver reads, and its layout.
@MainActor
struct CheckedFieldTests {
    typealias Written = LogCoverageTests.Written

    /// A value the tests check, which no log entry may hold.
    static let value = "asha@bank"
    static let english = Locale(identifier: "en")
    /// The app's line for a value it takes.
    static let holder = Text(verbatim: "Asha Kumar")
    /// The app's reason for a value it refuses, as a string, so the kit can speak it.
    static let unknownWords: String = "No account has this ID"

    /// A check that fails as a network would.
    struct Offline: Error {}

    /// The app's rule before any check: an ID needs an "@".
    static func rule(_ value: String) -> ValidationMessage? {
        value.contains("@") ? nil : ValidationMessage("Enter an ID like name@bank", reason: .format)
    }

    @Test("Submitting nothing does nothing; a value the app's rule refuses is refused at once; another starts a check")
    func submit() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = CheckedFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        func submit(_ text: String) -> CheckedFieldLook.Start {
            CheckedFieldLook.submit(
                text,
                validate: Self.rule,
                events: events,
                locale: Self.english,
                announcer: announcer
            )
        }
        #expect(submit("   ").isNothing)
        let refused = submit(" asha ")
        #expect(refused.refusal?.value == "asha", "trimmed")
        #expect(refused.refusal?.kind.refusal?.reason == .format)
        #expect(submit(" \(Self.value) ").checkedValue == Self.value, "trimmed")
        #expect(log.written == [
            Written(.info, "submitted"),
            Written(.warning, "rejected reason=format by=rule"),
            Written(.info, "submitted")
        ])
        #expect(heard.words == ["In progress"], "a refusal is told as it shows, with the other answers")
        #expect(!log.written.contains { $0.message.contains("asha") })
    }

    @Test("A check that ends is written: accepted at info, refused at warning with its reason, thrown at error")
    func run() async {
        let log = ComponentLog()
        let events = CheckedFieldEvents(log: log.log)
        let checked = HeldValue<[String]>([])
        let accepted = await CheckedFieldLook.run(
            { value in
                checked.value.append(value)
                return .accepted(Self.holder)
            },
            value: Self.value,
            events: events
        )
        #expect(accepted.answer?.kind.isAccepted == true)
        #expect(accepted.answer?.value == Self.value)
        let refused = await CheckedFieldLook.run(
            { _ in .rejected(ValidationMessage(Self.unknownWords, reason: .unavailable)) },
            value: Self.value,
            events: events
        )
        #expect(refused.answer?.kind.refusal?.reason == .unavailable)
        let failed = await CheckedFieldLook.run({ _ in throw Offline() }, value: Self.value, events: events)
        #expect(failed.answer?.kind.isFailure == true)
        let cancelled = await CheckedFieldLook.run(
            { _ in throw CancellationError() },
            value: Self.value,
            events: events
        )
        #expect(cancelled.answer == nil, "a check the app cancelled answers nothing")
        #expect(checked.value == [Self.value])
        #expect(log.written.map(\.level) == [.info, .warning, .error])
        #expect(Array(log.written.prefix(2)) == [
            Written(.info, "accepted"),
            Written(.warning, "rejected reason=unavailable by=check")
        ])
        #expect(log.written.last?.message.hasPrefix("failed error=") == true)
        for words in ["asha", "Asha Kumar", "No account"] {
            #expect(!log.written.contains { $0.message.contains(words) }, "\(words)")
        }
    }

    /// A check that awaits a URL session throws `URLError(.cancelled)` when the person leaves mid-check.
    @Test("A check cancelled with the view's task, as a URL session reports it, is neither written nor answered")
    func cancelledByURLSession() async {
        let log = ComponentLog()
        let events = CheckedFieldEvents(log: log.log)
        let check = Task { @MainActor in
            await CheckedFieldLook.run({ _ in throw URLError(.cancelled) }, value: Self.value, events: events)
        }
        check.cancel()
        #expect(await check.value.answer == nil)
        #expect(log.written.isEmpty)
    }

    @Test("Each answer is told: VoiceOver moves to the app's words, hears words the kit can read, and hears a failure")
    func tell() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        func tell(_ kind: CheckedFieldAnswer.Kind) -> Bool {
            CheckedFieldLook.tell(
                CheckedFieldAnswer(value: Self.value, kind: kind),
                failureWords: KitWords.couldNotDoThat,
                locale: Self.english,
                announcer: announcer
            )
        }
        let key: LocalizedStringKey = "Enter an ID like name@bank"
        let literal = ValidationMessage("Enter an ID like name@bank", reason: .format)
        #expect(tell(.accepted(Self.holder)), "the app's line: VoiceOver moves to it")
        #expect(!tell(.accepted(nil)), "no line: nothing to read")
        #expect(tell(.rejected(ValidationMessage(key, reason: .format))), "a key: VoiceOver moves to it")
        #expect(!tell(.rejected(literal)), "a literal: announced")
        #expect(!tell(.rejected(ValidationMessage(Self.unknownWords, reason: .unavailable))), "a string: announced")
        #expect(!tell(.failed))
        #expect(heard.words == [
            "Enter an ID like name@bank",
            "No account has this ID",
            "Couldn't do that. Try again."
        ])
    }

    @Test("An answer shows while the field holds the value it answers and no check runs; refusals and answers count up")
    func progress() throws {
        var progress = CheckedFieldProgress()
        #expect(progress.answer(for: Self.value) == nil)
        progress.begin(.nothing)
        #expect(progress.answers == 0)
        progress.begin(.checking(Self.value))
        #expect(progress.checking == Self.value)
        progress.end(.cancelled)
        #expect(progress.checking == nil, "a check the app cancelled ends, with no answer")
        #expect(progress.answers == 0)
        progress.begin(.checking(Self.value))
        progress.end(.answered(CheckedFieldAnswer(value: Self.value, kind: .accepted(Self.holder))))
        #expect(progress.checking == nil)
        #expect(progress.answers == 1)
        #expect(progress.answer(for: " \(Self.value) ") != nil, "the value as typed, trimmed")
        #expect(progress.answer(for: "asha@ban") == nil, "edited: back to typed")
        let refusal = try #require(Self.rule("asha"))
        progress.begin(.refused(CheckedFieldAnswer(value: "asha", kind: .rejected(refusal))))
        #expect(progress.refusals == 1)
        #expect(progress.answers == 2)
        #expect(progress.answer(for: "asha")?.kind.refusal?.reason == .format)
        progress.end(.answered(CheckedFieldAnswer(value: Self.value, kind: .failed)))
        #expect(progress.refusals == 1, "a failure is no refusal")
        progress.begin(.checking(Self.value))
        #expect(progress.answer(for: Self.value) == nil, "a check running hides the last answer")
    }

    @Test("The field is invalid while a refusal or a failure shows, never while an acceptance does")
    func invalid() {
        func answer(_ kind: CheckedFieldAnswer.Kind) -> CheckedFieldAnswer {
            CheckedFieldAnswer(value: Self.value, kind: kind)
        }
        #expect(!CheckedFieldLook.isInvalid(nil))
        #expect(!CheckedFieldLook.isInvalid(answer(.accepted(Self.holder))))
        #expect(CheckedFieldLook.isInvalid(answer(.rejected(ValidationMessage("Too short", reason: .tooShort)))))
        #expect(CheckedFieldLook.isInvalid(answer(.failed)))
    }

    @Test("VoiceOver reads its button with \"In progress\" while the app checks, and each answer's line by its words")
    func reading() {
        #expect(CheckedFieldLook.actionAccessibility(isChecking: false).value == nil)
        #expect(CheckedFieldLook.actionAccessibility(isChecking: true).value?.spokenEnglish == "In progress")
        #expect(CheckedFieldLook.actionAccessibility(isChecking: false).activation != nil, "activating it checks")
        let accepted = CheckedFieldLook.line(
            for: CheckedFieldAnswer(value: Self.value, kind: .accepted(Self.holder)),
            failureWords: KitWords.couldNotDoThat
        )
        #expect(accepted?.accessibility.label == .words(.given(Self.holder)))
        #expect(accepted?.isSuccess == true)
        let none = CheckedFieldLook.line(
            for: CheckedFieldAnswer(value: Self.value, kind: .accepted(nil)),
            failureWords: KitWords.couldNotDoThat
        )
        #expect(none == nil, "an acceptance with no line shows none")
        let failed = CheckedFieldLook.line(
            for: CheckedFieldAnswer(value: Self.value, kind: .failed),
            failureWords: KitWords.couldNotDoThat
        )
        #expect(failed?.accessibility.label.words?.spokenEnglish == "Couldn't do that. Try again.")
        #expect(failed?.isSuccess == false)
    }

    /// Draws `drawn` again until `isDone`, each time after letting the main actor run what the last change scheduled,
    /// such as the field's check: at most 20 turns, so a change that never shows fails the test rather than holding it.
    static func settle(_ drawn: DrawnAccessibility, until isDone: () -> Bool) async {
        for _ in 0..<20 where !isDone() {
            await Task.yield()
            drawn.redraw()
        }
    }
}

extension CheckedFieldLook.Start {
    /// Whether submitting started nothing.
    var isNothing: Bool {
        if case .nothing = self { true } else { false }
    }

    /// The refusal the app's rule gave at once, if it did.
    var refusal: CheckedFieldAnswer? {
        if case .refused(let answer) = self { answer } else { nil }
    }

    /// The value a check started for, if one did.
    var checkedValue: String? {
        if case .checking(let value) = self { value } else { nil }
    }
}

extension CheckedFieldLook.Ending {
    /// The answer a check that ended gave; nil for one cancelled, or whose answer the app holds.
    var answer: CheckedFieldAnswer? {
        if case .answered(let answer) = self { answer } else { nil }
    }

    /// The value whose work went through, for the answer the app holds; nil for any other ending.
    var heldValue: String? {
        if case .held(let value) = self { value } else { nil }
    }

    /// Whether the app cancelled its check.
    var isCancelled: Bool {
        if case .cancelled = self { true } else { false }
    }
}

extension CheckedFieldAnswer.Kind {
    /// Whether the app took the value.
    var isAccepted: Bool {
        if case .accepted = self { true } else { false }
    }

    /// The app's refusal, if it refused the value.
    var refusal: ValidationMessage? {
        if case .rejected(let message) = self { message } else { nil }
    }

    /// Whether the app's check threw.
    var isFailure: Bool {
        if case .failed = self { true } else { false }
    }
}
