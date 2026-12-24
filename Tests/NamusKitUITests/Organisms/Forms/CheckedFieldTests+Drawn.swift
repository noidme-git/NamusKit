import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A checked field drawn as a person uses it: its button checks, the app's line shows and goes, the rule's refusals
/// and a failure show, and the line sits under the field at the leading edge.
extension CheckedFieldTests {
    @Test("Drawn, its button checks the value typed, trimmed, and shows the app's line; an edit takes the line away")
    func drawnFlow() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let model = CheckedFieldModel(text: " \(Self.value) ", answer: .accepted(Self.holder))
        let drawn = DrawnAccessibility(
            CheckedFieldModelView(model: model)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
                .frame(width: 360)
                .log(log.log)
        )
        let line = ViewAccessibility.reading(.given(Self.holder))
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        await Self.settle(drawn) { drawn.applied.contains(line) }
        #expect(model.checked == [Self.value])
        #expect(drawn.applied.contains(line), "the app's line shows")
        model.text = "asha@bank2"
        await Self.settle(drawn) { !drawn.applied.contains(line) }
        #expect(!drawn.applied.contains(line), "edited: the line goes")
        #expect(heard.words == ["In progress"])
        let own = log.sink.entries.filter { $0.category == CheckedFieldEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "submitted"), Written(.info, "accepted")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("asha") && !$0.message.contains("Kumar") })
    }

    @Test("Drawn, a value the app's rule refuses shows its reason with no check; a check that throws says it failed")
    func drawnRefusals() async throws {
        let model = CheckedFieldModel(text: "asha", answer: .accepted(nil))
        let drawn = DrawnAccessibility(
            CheckedFieldModelView(model: model, validate: Self.rule)
                .environment(\.locale, Self.english)
                .frame(width: 360)
        )
        let action = CheckedFieldLook.actionAccessibility(isChecking: false)
        let refusal = try ViewAccessibility.reading(.given(#require(Self.rule("asha")).text))
        try drawn.activate { $0 == action }
        await Self.settle(drawn) { drawn.applied.contains(refusal) }
        #expect(drawn.applied.contains(refusal), "the rule's reason")
        #expect(model.checked.isEmpty, "no check for a value the rule refuses")
        model.text = Self.value
        model.fails = true
        let failure = ViewAccessibility.reading(.kit(KitWords.couldNotDoThat))
        await Self.settle(drawn) { !drawn.applied.contains(refusal) }
        try drawn.activate { $0 == action }
        await Self.settle(drawn) { drawn.applied.contains(failure) }
        #expect(drawn.applied.contains(failure), "the kit's words for a check that threw")
        #expect(model.checked == [Self.value])
    }

    @Test(
        "The app's line sits under the field and its button, at the leading edge",
        arguments: ComponentDirection.directions
    )
    func lineUnderField(direction: LayoutDirection) async throws {
        let probe = ComponentDirection.probe(ComponentDirection.blue)
        let model = CheckedFieldModel(text: Self.value, answer: .accepted(probe))
        let drawn = DrawnAccessibility(
            CheckedFieldModelView(model: model, actionTitle: ComponentDirection.probe(ComponentDirection.red))
                .frame(width: 360)
                .padding(8)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
                .environment(\._accessibilityReduceTransparency, true),
            theme: Theme.Family.solid.theme
        )
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        let answer = ViewAccessibility.reading(.given(probe))
        await Self.settle(drawn) { drawn.applied.contains(answer) }
        #expect(model.checked.count == 1)
        let image = try #require(drawn.draw())
        let pixels = try #require(Pixels(image))
        let placement = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: pixels,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        guard case .below = placement else {
            Issue.record("the line is \(placement) the button, \(direction)")
            return
        }
        let line = try #require(pixels.centreColumn(of: ComponentDirection.blue))
        let middle = Double(pixels.width) / 2
        let isLeading = direction == .leftToRight ? Double(line) < middle : Double(line) > middle
        #expect(isLeading, "the line starts at the leading edge, \(direction)")
    }

    @Test(
        "Its label shows above the field and its button, drawn only, as VoiceOver reads the field by it",
        arguments: ComponentDirection.directions
    )
    func labelAbove(direction: LayoutDirection) throws {
        let drawn = DrawnAccessibility(
            CheckedField(
                ComponentDirection.probe(ComponentDirection.red),
                text: .constant(""),
                prompt: Text(verbatim: "name@bank"),
                actionTitle: ComponentDirection.probe(ComponentDirection.blue)
            ) { _ in .accepted() }
                .frame(width: 360)
                .padding(8)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
                .environment(\._accessibilityReduceTransparency, true),
            theme: Theme.Family.solid.theme
        )
        let image = try #require(drawn.draw())
        let pixels = try #require(Pixels(image))
        let placement = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: pixels,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        guard case .below = placement else {
            Issue.record("the button is \(placement) the label, \(direction)")
            return
        }
        #expect(drawn.applied.contains(.hidden), "the label above is drawn only: the field is read by it")
    }

    /// The app's check, sending a value to its server, went on although the person left the screen: the field, gone,
    /// cut it off, as a coupon applied on the server but never told.
    @Test("A check runs to its end though the field goes first, and the field, gone, tells nothing of it")
    func runsToItsEnd() async throws {
        let gate = LoadGate()
        let heard = HeardAnnouncements()
        func field(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                CheckedField(
                    Text(verbatim: "Payment ID"),
                    text: .constant(Self.value),
                    actionTitle: Text(verbatim: "Verify")
                ) { _ in
                    await gate.load()
                    return .rejected(ValidationMessage(Self.unknownWords, reason: .unavailable))
                }
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
            }
        }
        let drawn = DrawnAccessibility(field(isShown: true))
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        await Self.settle(drawn) { gate.started == 1 }
        try #require(gate.started == 1, "the app is checking")
        drawn.show(field(isShown: false))
        gate.open()
        await Self.settle(drawn) { gate.finished == 1 }
        #expect(gate.finished == 1, "the check went on")
        #expect(gate.cancelled == 0, "never cut off as the field went")
        #expect(heard.words == ["In progress"], "nothing more: the field that would say so has gone")
        #expect(drawn.playedHaptics.isEmpty)
    }

    @Test(
        "Its label, button and an answer in Hindi, Tamil and Telugu show inside a narrow phone at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CheckedField(
                Text(verbatim: sample.label),
                text: .constant(""),
                actionTitle: Text(verbatim: sample.label)
            ) { _ in .accepted() },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
        try ComponentScripts.expectInside(
            CheckedFieldLineView(
                line: try #require(CheckedFieldLook.line(
                    for: CheckedFieldAnswer(value: Self.value, kind: .accepted(Text(verbatim: sample.title))),
                    failureWords: KitWords.couldNotDoThat
                ))
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}

/// An app's model around a checked field: the value typed, the answer its check gives, and the values it checked.
@Observable
private final class CheckedFieldModel {
    /// The value typed, or set by the app.
    var text: String
    /// Whether its check throws, as a network failing would.
    var fails = false
    /// The values checked, in order.
    private(set) var checked: [String] = []
    /// What each check answers.
    private let answer: CheckedField.Outcome

    /// A model holding `text`, whose check answers `answer`.
    init(text: String, answer: CheckedField.Outcome) {
        self.text = text
        self.answer = answer
    }

    /// Checks `value`, as an app's model does.
    func check(_ value: String) throws -> CheckedField.Outcome {
        checked.append(value)
        if fails {
            throw CheckedFieldTests.Offline()
        }
        return answer
    }
}

/// The model drawn: its checked field, over the model's value.
private struct CheckedFieldModelView: View {
    let model: CheckedFieldModel
    var validate: (String) -> ValidationMessage? = { _ in nil }
    var actionTitle = Text(verbatim: "Verify")

    var body: some View {
        CheckedField(
            Text(verbatim: "Payment ID"),
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            actionTitle: actionTitle,
            validate: validate
        ) { value in
            try model.check(value)
        }
    }
}
