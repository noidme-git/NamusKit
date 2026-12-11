import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct StatusTimelineTests {
    @Test("The latest step is the last that isn't upcoming, and none before any is reached")
    func latest() {
        let steps = StepProgressTests.steps([.complete, .failed, .upcoming])
        #expect(StatusTimelineLook.latest(of: steps) == StatusTimelineLook.Latest(index: 1, status: .failed))
        #expect(StatusTimelineLook.latest(of: StepProgressTests.steps([.upcoming, .upcoming, .upcoming])) == nil)
    }

    @Test(
        "Each step reads its words, then its status",
        arguments: [
            (ProgressStep.Status.upcoming, "Not started"),
            (.current, "Current"),
            (.complete, "Done"),
            (.failed, "Failed")
        ]
    )
    func words(status: ProgressStep.Status, value: String) {
        let step = ProgressStep(id: "one", title: Text(verbatim: "Shipped"), status: status)
        let accessibility = StatusTimelineLook.accessibility(of: step, isExpandable: false, isExpanded: true)
        #expect(accessibility.element == .combined)
        #expect(accessibility.englishValue == value)
        #expect(accessibility.hint == nil)
    }

    @Test("A step with a detail is a button that says whether it shows or hides it")
    func hints() {
        let step = ProgressSampleView.order[1]
        let collapsed = StatusTimelineLook.accessibility(of: step, isExpandable: true, isExpanded: false)
        #expect(collapsed.element == .asDrawn)
        #expect(collapsed.englishHint == "Shows the details")
        let expanded = StatusTimelineLook.accessibility(of: step, isExpandable: true, isExpanded: true)
        #expect(expanded.englishHint == "Hides the details")
        let applied = AppliedAccessibilityReading.values(in: StatusTimeline(ProgressSampleView.order))
        #expect(applied.contains(collapsed))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(StatusTimelineLook.accessibility))
    }

    @Test("A tap shows a step's detail, a second hides it, each written with the step's number")
    func toggling() {
        let sink = InMemoryLogSink()
        let events = StatusTimelineEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let expanded = HeldValue<Set<ProgressStep.ID>>([])
        StatusTimeline.toggle("shipped", at: 1, in: expanded.binding, events: events)
        #expect(expanded.value == ["shipped"])
        StatusTimeline.toggle("shipped", at: 1, in: expanded.binding, events: events)
        #expect(expanded.value.isEmpty)
        #expect(sink.entries.map(\.message) == ["expanded step=2", "collapsed step=2"])
        #expect(sink.entries.allSatisfy { $0.level == .info && $0.category == "ui.status-timeline" })
    }

    @Test("Its tokens pick the title's role, the space between steps and how dates are written")
    func tokens() {
        #expect(StatusTimelineTokens().resolvedTitleTextRole == .emphasis)
        #expect(StatusTimelineTokens().resolvedDateStyle == .date)
        let merged = StatusTimelineTokens(spacing: 4).overridden(by: StatusTimelineTokens(dateStyle: .compact))
        #expect(merged == StatusTimelineTokens(spacing: 4, dateStyle: .compact))
    }
}
