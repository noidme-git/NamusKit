import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A checked field whose answer the app holds apart from its work on a value, as a coupon's status is: the work ends
/// held, the field takes the app's refusal as it next draws, and shows the refusal as the app changes it outside a
/// check.
extension CheckedFieldTests {
    @Test("Work whose answer the app holds ends held, writing nothing yet; one that throws fails; a cancel just ends")
    func runHeld() async {
        let log = ComponentLog()
        let events = CheckedFieldEvents(log: log.log)
        let worked = HeldValue<[String]>([])
        let went = await CheckedFieldLook.run(
            CheckedFieldAnswers.held(nil) { worked.value.append($0) }.check,
            value: Self.value,
            events: events
        )
        #expect(went.heldValue == Self.value)
        #expect(worked.value == [Self.value])
        #expect(log.written.isEmpty, "the answer isn't known until the field takes it")
        let failed = await CheckedFieldLook.run(
            CheckedFieldAnswers.held(nil) { _ in throw Offline() }.check,
            value: Self.value,
            events: events
        )
        #expect(failed.answer?.kind.isFailure == true)
        let cancelled = await CheckedFieldLook.run(
            CheckedFieldAnswers.held(nil) { _ in throw CancellationError() }.check,
            value: Self.value,
            events: events
        )
        #expect(cancelled.isCancelled)
        #expect(log.written.map(\.level) == [.error])
    }

    @Test("Work that went through takes the app's refusal as a check's answer: written, counted and told")
    func heldAnswer() throws {
        let log = ComponentLog()
        let events = CheckedFieldEvents(log: log.log)
        let refusal = ValidationMessage(Self.unknownWords, reason: .unavailable)
        var progress = CheckedFieldProgress()
        progress.begin(.checking(Self.value))
        progress.end(.held(Self.value))
        #expect(progress.checking == nil)
        #expect(progress.awaitingHeld == Self.value)
        #expect(progress.answer(for: Self.value) == nil, "nothing shows until the field takes the app's answer")
        progress.endHeld(CheckedFieldLook.heldAnswer(refusal, value: Self.value, events: events))
        #expect(progress.awaitingHeld == nil)
        #expect(progress.answer(for: Self.value)?.kind.refusal?.reason == .unavailable)
        #expect(progress.refusals == 1, "a refusal of what a person submitted plays the warning haptic")
        #expect(progress.answers == 1)
        let taken = CheckedFieldLook.heldAnswer(nil, value: Self.value, events: events)
        #expect(taken.kind.isAccepted, "with no refusal held, the app took the value")
        #expect(log.written == [
            Written(.warning, "rejected reason=unavailable by=check"),
            Written(.info, "accepted")
        ])
    }

    @Test("The app's refusal changed outside a check shows and is told, never played; one the field appears with isn't")
    func heldOutsideCheck() {
        let refused = CheckedFieldAnswer(
            value: Self.value,
            kind: .rejected(ValidationMessage(Self.unknownWords, reason: .unavailable))
        )
        var progress = CheckedFieldProgress()
        progress.show(refused, tells: false)
        #expect(progress.answer(for: Self.value) != nil, "the field appears with the app's refusal")
        #expect(progress.answers == 0, "and doesn't tell it")
        progress.show(refused, tells: true)
        #expect(progress.answers == 1, "the app changed it: told")
        #expect(progress.refusals == 0, "no person submitted it: no haptic")
        progress.show(nil, tells: true)
        #expect(progress.answer(for: Self.value) == nil, "the app holds none: none shows")
        #expect(progress.answers == 1, "and nothing is told")
    }

    @Test("Drawn, the refusal the app set while its work ran shows, is told and played; changed later, told only")
    func drawnHeld() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let model = HeldAnswerModel()
        let drawn = DrawnAccessibility(
            HeldAnswerView(model: model)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
                .frame(width: 360)
                .log(log.log)
        )
        let unknown = ViewAccessibility.reading(.given(Text(Self.unknownWords)))
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        await Self.settle(drawn) { drawn.applied.contains(unknown) }
        #expect(drawn.applied.contains(unknown), "the app's refusal shows")
        #expect(model.worked == [Self.value])
        #expect(heard.words == ["In progress", Self.unknownWords])
        #expect(drawn.playedHaptics == [.warning])
        model.refusal = nil
        await Self.settle(drawn) { !drawn.applied.contains(unknown) }
        #expect(!drawn.applied.contains(unknown), "the app holds none: it goes")
        let expired = "This code has expired"
        model.refusal = ValidationMessage(expired, reason: .unavailable)
        let shown = ViewAccessibility.reading(.given(Text(expired)))
        await Self.settle(drawn) { drawn.applied.contains(shown) }
        #expect(drawn.applied.contains(shown))
        #expect(heard.words == ["In progress", Self.unknownWords, expired])
        #expect(drawn.playedHaptics == [.warning], "no person submitted it: no haptic")
        let own = log.sink.entries.filter { $0.category == CheckedFieldEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "submitted"), Written(.warning, "rejected reason=unavailable by=check")])
    }
}

/// An app's model whose work on a value sets the answer it holds, as a cart sets a coupon's status.
@MainActor
@Observable
private final class HeldAnswerModel {
    /// The refusal the app holds; nil for none.
    var refusal: ValidationMessage?
    /// The values worked on, in order.
    private(set) var worked: [String] = []

    /// Works on `value`, refusing it, as an app's model does.
    func work(_ value: String) {
        worked.append(value)
        refusal = ValidationMessage(CheckedFieldTests.unknownWords, reason: .unavailable)
    }
}

/// The model drawn: a checked field whose answer is the model's refusal.
private struct HeldAnswerView: View {
    let model: HeldAnswerModel

    var body: some View {
        CheckedField(
            Text(verbatim: "Payment ID"),
            text: .constant(CheckedFieldTests.value),
            prompt: nil,
            actionTitle: Text(verbatim: "Verify"),
            validate: { _ in nil },
            failureWords: KitWords.couldNotDoThat,
            spacing: nil,
            answers: .held(model.refusal) { model.work($0) }
        )
    }
}
