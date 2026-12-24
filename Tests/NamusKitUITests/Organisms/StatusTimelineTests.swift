import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct StatusTimelineTests {
    /// A delivery's history: placed, then shipped with a detail to show, then delivered, still to come.
    static let order = [
        ProgressStep(id: "placed", title: Text(verbatim: "Placed"), status: .complete),
        ProgressStep(
            id: "shipped",
            title: Text(verbatim: "Shipped"),
            detail: Text(verbatim: "Left the warehouse"),
            status: .current
        ),
        ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), status: .upcoming)
    ]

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
        let step = Self.order[1]
        let collapsed = StatusTimelineLook.accessibility(of: step, isExpandable: true, isExpanded: false)
        #expect(collapsed.element == .asDrawn)
        #expect(collapsed.englishHint == "Shows the details")
        let expanded = StatusTimelineLook.accessibility(of: step, isExpandable: true, isExpanded: true)
        #expect(expanded.englishHint == "Hides the details")
        let applied = AppliedAccessibilityReading.values(in: StatusTimeline(Self.order))
        #expect(applied.contains(collapsed))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(StatusTimelineLook.accessibility))
    }

    /// The timeline was an unnamed container, so VoiceOver never said what it had entered.
    @Test("The timeline is a group named \"History\", and its statuses are keyed by their use")
    func groupName() {
        #expect(StatusTimelineLook.accessibility.element == .container)
        #expect(StatusTimelineLook.accessibility.englishLabel == "History")
        // A "Done" button or a "Current" location elsewhere never shares a status's translations.
        #expect(StatusTimelineLook.statusWords(.complete).key == "step-status.done")
        #expect(StatusTimelineLook.statusWords(.current).key == "step-status.current")
    }

    @Test(
        "Each step's marker is at the leading edge: the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func mirrors(family: Theme.Family) throws {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            // Only the current step's marker is filled with the accent.
            let fill = family.theme.palette(for: .light).accent.fill
            let view = StatusTimeline(StepProgressTests.steps([.current]))
                .frame(width: 300)
                .theme(family.theme)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
            let pixels = try #require(OffscreenDrawing.image(of: view).flatMap(Pixels.init))
            let third = pixels.width / 3
            let left = pixels.count(of: fill, inColumns: 0..<third)
            let right = pixels.count(of: fill, inColumns: (pixels.width - third)..<pixels.width)
            if direction == .leftToRight {
                #expect(left > 0 && right == 0, "\(family)")
            } else {
                #expect(right > 0 && left == 0, "\(family)")
            }
        }
    }

    @Test("A new latest step is announced through the environment's announcer, and written with its number")
    func announcesThroughAnnouncer() {
        let sink = InMemoryLogSink()
        let heard = HeardAnnouncements()
        StatusTimelineLook.announce(
            StatusTimelineLook.Latest(index: 2, status: .current),
            in: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: StatusTimelineEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        )
        #expect(heard.words == ["Status updated"])
        #expect(sink.entries.map(\.message) == ["currentChanged step=3 status=current"])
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
