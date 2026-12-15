import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The step flow template: its proxy moving the task on and back, steps that don't let people on, what it writes, and
/// its summary's side in both directions.
@MainActor
struct StepFlowTemplateTests {
    @Test("Next goes on one step where the step lets people, and never past the last; back goes to the step before")
    func moves() {
        let state = FlowState(step: 0)
        state.proxy(count: 3).next()
        #expect(state.step == 1)
        state.proxy(count: 3).next()
        #expect(state.step == 2)
        #expect(state.proxy(count: 3).isLast)
        state.proxy(count: 3).next()
        #expect(state.step == 2)
        state.proxy(count: 3).back()
        #expect(state.step == 1)
        state.proxy(count: 3).back()
        #expect(state.proxy(count: 3).isFirst)
        state.proxy(count: 3).back()
        #expect(state.step == 0)
        #expect(state.blocked == 0)
    }

    @Test("Next from a step that doesn't let people on stays put, and counts the try")
    func blocked() {
        let state = FlowState(step: 1)
        state.proxy(count: 3, canContinue: false).next()
        state.proxy(count: 3, canContinue: false).next()
        #expect(state.step == 1)
        #expect(state.blocked == 2)
        // Back still goes back.
        state.proxy(count: 3, canContinue: false).back()
        #expect(state.step == 0)
    }

    @Test("A step the app set past the end goes back to the last step")
    func backFromPastTheEnd() {
        let state = FlowState(step: 7)
        state.proxy(count: 3).back()
        #expect(state.step == 2)
    }

    @Test("A flow drawn under a log writes each move between steps, whoever moves it, steps numbered from 1")
    func drawnMoves() {
        let sink = InMemoryLogSink()
        let state = FlowState(step: 0)
        func flow() -> some View {
            StepFlowTemplate(step: state.binding, count: 3) {
                Text(verbatim: LogCoverageTests.appText)
            } bar: { proxy in
                Button(LogCoverageTests.appText) { proxy.next() }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(flow())
        state.proxy(count: 3).next()
        stage.show(flow())
        state.proxy(count: 3, canContinue: false).next()
        stage.show(flow())
        state.proxy(count: 3).back()
        stage.show(flow())
        let written = sink.entries.filter { $0.category == StepFlowTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "navigated from=1 to=2"),
            LogCoverageTests.Written(.notice, "navigated from=2 to=1")
        ])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("A blocked try is a warning naming the step people are on, from 1")
    func blockedEntry() {
        let sink = InMemoryLogSink()
        let events = StepFlowTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        events.stepBlocked(1)
        events.navigated(from: 0, to: 1)
        events.navigated(from: -2, to: 0)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.warning, "stepBlocked step=2"),
            LogCoverageTests.Written(.notice, "navigated from=1 to=2"),
            LogCoverageTests.Written(.notice, "navigated from=1 to=1")
        ])
    }

    @Test("The back button and the summary's label are the kit's words, keyed to the flow")
    func words() {
        #expect(StepFlowTemplateLook.backWords.key == "step-flow-template.back")
        #expect(StepFlowTemplateLook.summaryWords.key == "step-flow-template.summary")
    }

    @Test(
        "On a wide screen the summary sits at the trailing side: the right, or the left right to left",
        arguments: ComponentDirection.directions
    )
    func summaryTrails(direction: LayoutDirection) throws {
        let marker: SRGBColor = 0xFF00FF
        let flow = StepFlowTemplate(step: .constant(0), count: 2) {
            Text(verbatim: "Address")
        } summary: {
            Rectangle()
                .fill(Color(marker))
                .frame(height: 120)
        }
        .frame(width: 820, height: 480)
        try ComponentDirection.expect(marker, isLeading: false, in: flow, family: .solid, direction: direction)
    }
}

/// Where a test keeps a flow's step and its blocked tries, as an app's state would.
@MainActor
private final class FlowState {
    var step: Int
    var blocked = 0

    init(step: Int) {
        self.step = step
    }

    /// A binding to the step, as an app's state gives one.
    var binding: Binding<Int> {
        Binding(get: { self.step }, set: { self.step = $0 })
    }

    /// A proxy over this state, as the template builds one each time it draws.
    func proxy(count: Int, canContinue: Bool = true) -> StepFlowProxy {
        StepFlowProxy(
            step: binding,
            count: count,
            canContinue: canContinue,
            blocked: Binding(get: { self.blocked }, set: { self.blocked = $0 })
        )
    }
}
