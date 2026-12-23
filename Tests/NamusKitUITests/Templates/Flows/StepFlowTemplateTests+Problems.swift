import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The step flow template's fields in error: what to fix after a try, where it takes people, and finishing.
extension StepFlowTemplateTests {
    /// A step's fields in error had no summary: a try to go on stayed put with a haptic alone, and VoiceOver and the
    /// keyboard stayed where they were.
    @Test("A try to go on from a step with fields in error stays, shows what to fix and writes how many")
    func problemsShown() throws {
        let sink = InMemoryLogSink()
        let kept = KeptStepFlowProxy()
        let read = KeptAccessibility()
        let state = FlowState(step: 0)
        func flow() -> some View {
            StepFlowHost(step: state.binding, problems: [.name, .phone], kept: kept)
                .frame(width: 390, height: 640)
                .overlayPreferenceValue(AppliedAccessibility.self) { applied in
                    read.keep(applied)
                }
                .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(flow())
        let headings = read.headingCount
        let proxy = try #require(kept.proxy)
        #expect(!proxy.canContinue, "fields in error keep people on the step")
        proxy.next()
        // The try is heard in the update that draws it, and the summary drawn in the next.
        stage.show(flow())
        stage.show(flow())
        #expect(state.step == 0)
        #expect(read.headingCount == headings + 1, "the summary's heading")
        let written = sink.entries.filter { $0.category == StepFlowTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.warning, "stepBlocked step=1 fieldCount=2")
        ])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("What to fix waits for a try, then clears on the next step until people try there")
    func problemsWaitForATry() {
        let kept = KeptStepFlowProxy()
        let read = KeptAccessibility()
        let state = FlowState(step: 0)
        func flow(_ problems: [FormHostField]) -> some View {
            StepFlowHost(step: state.binding, problems: problems, kept: kept)
                .frame(width: 390, height: 640)
                .overlayPreferenceValue(AppliedAccessibility.self) { applied in
                    read.keep(applied)
                }
        }
        let stage = Stage(flow([.name]))
        let headings = read.headingCount
        stage.show(flow([.name]))
        #expect(read.headingCount == headings, "no summary before a try")
        kept.proxy?.next()
        stage.show(flow([.name]))
        stage.show(flow([.name]))
        #expect(read.headingCount == headings + 1)
        // Fixed, people go on; the next step's fields are in error before anyone tries there.
        stage.show(flow([]))
        kept.proxy?.next()
        stage.show(flow([]))
        #expect(state.step == 1)
        stage.show(flow([.phone]))
        #expect(read.headingCount == headings, "cleared on the new step")
        kept.proxy?.next()
        stage.show(flow([.phone]))
        stage.show(flow([.phone]))
        #expect(read.headingCount == headings + 1, "until people try there")
    }

    @Test("A refused try takes people to the first field in error, or VoiceOver to the summary")
    func refuse() {
        func problem(_ field: FormHostField) -> FormProblem<FormHostField> {
            FormProblem(
                field,
                name: Text(verbatim: LogCoverageTests.appText),
                ValidationMessage(LogCoverageTests.appText, reason: .missing)
            )
        }
        let events = StepFlowTemplateEvents(log: Log(category: "app", sink: InMemoryLogSink(), minimumLevel: .debug))
        let problems = [problem(.phone), problem(.name), problem(.phone)]
        var tries = TemplateProblemTries()
        let field = StepFlowTemplateLook.refuse(
            step: 0, problems: problems, tries: &tries, isVoiceOverOn: false, events: events
        )
        #expect(field == .phone)
        #expect(tries == TemplateProblemTries(hasTried: true, refusals: 1))
        let underVoiceOver = StepFlowTemplateLook.refuse(
            step: 0, problems: problems, tries: &tries, isVoiceOverOn: true, events: events
        )
        #expect(underVoiceOver == nil, "VoiceOver moves to the summary instead")
        #expect(tries.refusals == 2)
        var none = TemplateProblemTries()
        let nothing = StepFlowTemplateLook.refuse(
            step: 0, problems: [FormProblem<FormHostField>](), tries: &none, isVoiceOverOn: false, events: events
        )
        #expect(nothing == nil)
        #expect(none == TemplateProblemTries(), "a try without fields in error shows nothing")
    }

    @Test("Finish runs the app's action where the step lets people go on; otherwise it stays and counts the try")
    func finish() {
        let state = FlowState(step: 2)
        var finished = 0
        state.proxy(count: 3, canContinue: false).finish { finished += 1 }
        #expect(finished == 0)
        #expect(state.blocked == 1)
        state.proxy(count: 3).finish { finished += 1 }
        #expect(finished == 1)
        #expect(state.step == 2, "the task's end is the app's")
        #expect(state.blocked == 1)
    }

    @Test("Both templates draw the one summary of what to fix after a refused try")
    func oneSummary() throws {
        let read = KeptAccessibility()
        func drawn(_ view: some View) -> some View {
            view.frame(width: 390, height: 640)
                .overlayPreferenceValue(AppliedAccessibility.self) { applied in
                    read.keep(applied)
                }
        }
        func summaries() -> Int {
            read.applied.filter { $0 == TemplateProblemsLook.heading }.count
        }
        let keptForm = KeptFormProxy()
        let form = Stage(drawn(FormHost(problems: [.name], kept: keptForm)))
        let beforeSave = summaries()
        try #require(keptForm.proxy).save()
        form.show(drawn(FormHost(problems: [.name], kept: keptForm)))
        #expect(summaries() == beforeSave + 1)
        let keptFlow = KeptStepFlowProxy()
        let state = FlowState(step: 0)
        let flow = Stage(drawn(StepFlowHost(step: state.binding, problems: [.name], kept: keptFlow)))
        let beforeTry = summaries()
        try #require(keptFlow.proxy).next()
        flow.show(drawn(StepFlowHost(step: state.binding, problems: [.name], kept: keptFlow)))
        flow.show(drawn(StepFlowHost(step: state.binding, problems: [.name], kept: keptFlow)))
        #expect(summaries() == beforeTry + 1)
    }
}

/// A flow of three steps, as an app's screen holds one, whose step has the fields `problems` names in error, each named
/// in the app's words; its bar keeps the proxy it's given.
private struct StepFlowHost: View {
    let step: Binding<Int>
    let problems: [FormHostField]
    let kept: KeptStepFlowProxy

    @FocusState private var focus: FormHostField?
    @State private var name = LogCoverageTests.appText

    var body: some View {
        StepFlowTemplate(
            step: step,
            count: 3,
            focus: $focus,
            problems: problems.map { field in
                FormProblem(
                    field,
                    name: Text(verbatim: LogCoverageTests.appText),
                    ValidationMessage(LogCoverageTests.appText, reason: .missing)
                )
            }
        ) {
            TextField(text: $name) { Text(verbatim: LogCoverageTests.appText) }
                .formField(.name, focus: $focus)
        } bar: { proxy in
            kept.keep(proxy)
        }
    }
}
