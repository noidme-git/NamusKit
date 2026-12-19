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

    @Test("Next on the last step does nothing, even where the step doesn't let people on: the task's end is the app's")
    func nextOnTheLastStep() {
        let state = FlowState(step: 2)
        state.proxy(count: 3, canContinue: false).next()
        #expect(state.step == 2)
        #expect(state.blocked == 0)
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

    @Test("A try to go on from a step that doesn't let people, through the proxy the bar is given, is written")
    func drawnBlockedTry() {
        let sink = InMemoryLogSink()
        let kept = KeptStepFlowProxy()
        func flow() -> some View {
            StepFlowTemplate(step: .constant(1), count: 3, canContinue: false) {
                Text(verbatim: LogCoverageTests.appText)
            } bar: { proxy in
                kept.keep(proxy)
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        let stage = Stage(flow())
        kept.proxy?.next()
        stage.show(flow())
        let written = sink.entries.filter { $0.category == StepFlowTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.warning, "stepBlocked step=2")
        ])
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
        #expect(TemplateStepsLook.backWords.key == "step-flow-template.back")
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

    @Test("Beside the summary, the step gets what the theme's layout gives it: the margin outside, the gutter between")
    func columnsFollowTheLayout() throws {
        var layout = Theme.Layout.standard
        layout.regular.margin = 40
        layout.regular.gutter = 8
        layout.regular.minimumColumnWidth = 180
        layout.sideColumnWidth = 320
        var theme = Theme.Family.solid.theme
        theme.layout = layout
        #expect(!theme.verify().contains(.sideColumnTooWide))
        let flow = StepFlowTemplate(step: .constant(0), count: 2) {
            TemplateDrawing.bar(ComponentDirection.red)
        } summary: {
            TemplateDrawing.bar(ComponentDirection.blue)
        }
        .frame(width: 600, height: 400)
        .theme(theme)
        let pixels = try TemplateDrawing.draw(flow)
        // 600 points: a 40-point margin, the step's 192, the 8-point gutter, the summary's 320, a 40-point margin.
        #expect(pixels.columnSpan(showing: ComponentDirection.red) == 40...231)
        #expect(pixels.columnSpan(showing: ComponentDirection.blue) == 240...559)
    }

    @Test("A summary the app leaves empty takes no side column: the step keeps the readable width in the middle")
    func emptySummary() throws {
        let showsSummary = false
        let flow = StepFlowTemplate(step: .constant(0), count: 2) {
            TemplateDrawing.bar(ComponentDirection.red)
        } summary: {
            if showsSummary {
                TemplateDrawing.bar(ComponentDirection.blue)
            }
        }
        .frame(width: 1_180, height: 400)
        // 1,180 points, the 672-point readable width in the middle.
        #expect(try TemplateDrawing.draw(flow).columnSpan(showing: ComponentDirection.red) == 254...925)
    }

    @Test("At accessibility text sizes the summary opens at the top of the step, in its column, not pinned over it")
    func summaryScrollsAtLargeText() throws {
        let flow = StepFlowTemplate(step: .constant(0), count: 2) {
            TemplateDrawing.bar(ComponentDirection.red)
        } progress: {
            Text(verbatim: "Step 1 of 2")
        } summary: {
            Text(verbatim: "2 items")
        } summaryLabel: {
            TemplateDrawing.bar(ComponentDirection.blue)
                .frame(width: 40)
        }
        .frame(width: 1_180, height: 900)
        .environment(\.dynamicTypeSize, .accessibility5)
        let label = try #require(try TemplateDrawing.draw(flow).columnSpan(showing: ComponentDirection.blue))
        // In the step's column, past its 254-point readable inset, rather than in a bar at the 24-point margin.
        #expect(label.lowerBound >= 254)
    }

    @Test("A summary label the app fills with nothing, as an `if` that's false, reads the kit's Summary, as none does")
    func unfilledSummaryLabel() throws {
        let showsTotal = false
        let unfilled = StepFlowTemplate(step: .constant(0), count: 2) {
            Text(verbatim: "Address")
        } summary: {
            Text(verbatim: "2 items")
        } summaryLabel: {
            if showsTotal {
                TemplateDrawing.bar(ComponentDirection.blue)
                    .frame(width: 40)
            }
        }
        .frame(width: 390, height: 400)
        let unlabelled = StepFlowTemplate(step: .constant(0), count: 2) {
            Text(verbatim: "Address")
        } summary: {
            Text(verbatim: "2 items")
        }
        .frame(width: 390, height: 400)
        let labelled = StepFlowTemplate(step: .constant(0), count: 2) {
            Text(verbatim: "Address")
        } summary: {
            Text(verbatim: "2 items")
        } summaryLabel: {
            TemplateDrawing.bar(ComponentDirection.blue)
                .frame(width: 40)
        }
        .frame(width: 390, height: 400)
        let kits = try TemplateDrawing.draw(unlabelled)
        #expect(!kits.matches(try TemplateDrawing.draw(labelled)), "a label of the app's own is drawn in its place")
        #expect(try TemplateDrawing.draw(unfilled).matches(kits))
    }

    @Test("A flow with no progress and no summary pins no bar above the step")
    func noBarWithoutProgress() throws {
        let flow = StepFlowTemplate(step: .constant(0), count: 2) {
            TemplateDrawing.bar(ComponentDirection.red)
        }
        .frame(width: 390, height: 400)
        let large = ResolvedTheme(theme: Theme.Family.solid.theme, settings: .standard).spacing.large
        let rows = try #require(try TemplateDrawing.draw(flow).rowSpan(showing: ComponentDirection.red))
        #expect(rows.lowerBound == Int(large))
    }
}

/// Keeps the proxy a flow hands its bar, as an app's bar holds it to act on.
@MainActor
private final class KeptStepFlowProxy {
    var proxy: StepFlowProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: StepFlowProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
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
