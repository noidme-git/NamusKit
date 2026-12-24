import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A long history collapsed to its newest steps, under "Show All", which reveals the older ones and stays open.
@MainActor
struct StatusTimelineCollapsedTests {
    /// Steps of `statuses`, oldest first, titled by their place unless `titles` gives one.
    static func steps(_ statuses: [ProgressStep.Status], titles: [Int: Text] = [:]) -> [ProgressStep] {
        statuses.enumerated().map { index, status in
            ProgressStep(id: "step\(index)", title: titles[index] ?? Text(verbatim: "Step \(index)"), status: status)
        }
    }

    /// Four steps done, one current and two to come.
    static let history: [ProgressStep.Status] = [
        .complete, .complete, .complete, .complete, .current, .upcoming, .upcoming
    ]

    /// How many steps of `statuses` a timeline collapsed to `collapsedCount` hides.
    static func hidden(_ statuses: [ProgressStep.Status], collapsedCount: Int?, isShowingAll: Bool = false) -> Int {
        StatusTimelineLook.hiddenCount(
            of: steps(statuses),
            collapsedCount: collapsedCount,
            isShowingAll: isShowingAll
        )
    }

    @Test("Collapsed, it hides the steps older than the newest it keeps; the steps to come always show")
    func hidden() {
        #expect(Self.hidden(Self.history, collapsedCount: 2) == 3, "the newest two reached show")
        #expect(Self.hidden(Self.history, collapsedCount: 5) == 0, "room for every step reached")
        #expect(Self.hidden(Self.history, collapsedCount: 10) == 0)
        #expect(Self.hidden(Self.history, collapsedCount: 0) == 5, "only the steps to come")
        #expect(Self.hidden(Self.history, collapsedCount: -1) == 5, "none reached shown, not fewer")
        #expect(Self.hidden(Self.history, collapsedCount: nil) == 0, "not collapsed")
        #expect(Self.hidden(Self.history, collapsedCount: 2, isShowingAll: true) == 0, "shown all")
        #expect(Self.hidden([.complete, .complete, .failed], collapsedCount: 1) == 2, "a failed step is reached")
        #expect(Self.hidden([.upcoming, .upcoming, .upcoming], collapsedCount: 1) == 0, "none reached yet")
    }

    @Test("Collapsed, it draws the newest steps under Show All; whole, every step and no button")
    func drawnReading() {
        let steps = Self.steps(Self.history)
        let done = StatusTimelineLook.accessibility(of: steps[0], isExpandable: false, isExpanded: true)
        let upcoming = StatusTimelineLook.accessibility(of: steps[6], isExpandable: false, isExpanded: true)
        let collapsed = AppliedAccessibilityReading.values(
            in: StatusTimeline(steps, expandsDetails: false, collapsedCount: 2).frame(width: 300)
        )
        #expect(collapsed.filter { $0 == done }.count == 1, "the newest done step, with the current one")
        #expect(collapsed.filter { $0 == upcoming }.count == 2)
        #expect(collapsed.contains(ButtonChromeLook.labelAccessibility), "Show All")
        #expect(collapsed.contains(StatusTimelineLook.accessibility), "still the History group")
        let whole = AppliedAccessibilityReading.values(
            in: StatusTimeline(steps, expandsDetails: false).frame(width: 300)
        )
        #expect(whole.filter { $0 == done }.count == 4)
        #expect(!whole.contains(ButtonChromeLook.labelAccessibility), "nothing to show")
        // The app's own record of the details shown collapses too.
        let kept = AppliedAccessibilityReading.values(
            in: StatusTimeline(steps, expanded: .constant([]), collapsedCount: 2).frame(width: 300)
        )
        #expect(kept.filter { $0 == done }.count == 1)
    }

    @Test("Once Show All reveals the older steps, VoiceOver moves to the oldest, as the button goes")
    func focusAfterShowingAll() {
        let steps = Self.steps(Self.history)
        #expect(StatusTimelineLook.firstRevealed(steps, collapsedCount: 2) == "step0")
        #expect(StatusTimelineLook.firstRevealed(steps, collapsedCount: -1) == "step0")
        #expect(StatusTimelineLook.firstRevealed(steps, collapsedCount: 5) == nil, "none was hidden")
        #expect(StatusTimelineLook.firstRevealed(steps, collapsedCount: nil) == nil)
    }

    @Test("Show All reveals every step, written at info, with how many it revealed at debug; never a step's words")
    func showAll() {
        let log = ComponentLog()
        let isShowingAll = HeldValue(false)
        StatusTimelineLook.showAll(
            isShowingAll.binding,
            revealing: 3,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: StatusTimelineEvents(log: log.log)
        )
        #expect(isShowingAll.value)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "showAll"),
            LogCoverageTests.Written(.debug, "revealed count=3")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == StatusTimelineEvents.category })
        // Drawing a collapsed timeline writes nothing of its own until the latest step changes.
        let drawn = ComponentLog()
        _ = Stage(StatusTimeline(Self.steps(Self.history), collapsedCount: 2).log(drawn.log))
        #expect(!drawn.sink.entries.contains { $0.category == StatusTimelineEvents.category })
    }

    @Test(
        "Collapsed, the oldest steps go and the newest show, the markers at the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        let steps = Self.steps(
            [.complete, .complete, .current, .upcoming],
            titles: [
                0: ComponentDirection.probe(ComponentDirection.blue),
                2: ComponentDirection.probe(ComponentDirection.red)
            ]
        )
        let collapsed = try ComponentDirection.draw(
            StatusTimeline(steps, expandsDetails: false, collapsedCount: 1).frame(width: 300),
            in: family,
            direction: direction
        )
        #expect(collapsed.rows(showing: ComponentDirection.blue).isEmpty, "\(family), \(direction): the oldest goes")
        #expect(!collapsed.rows(showing: ComponentDirection.red).isEmpty, "\(family), \(direction): the newest shows")
        // Only the current step's marker is filled with the accent: on the leading side, under Show All.
        let fill = family.theme.palette(for: .light).accent.fill
        let third = collapsed.width / 3
        let left = collapsed.count(of: fill, inColumns: 0..<third)
        let right = collapsed.count(of: fill, inColumns: (collapsed.width - third)..<collapsed.width)
        if direction == .leftToRight {
            #expect(left > 0 && right == 0, "\(family)")
        } else {
            #expect(right > 0 && left == 0, "\(family)")
        }
        let whole = try ComponentDirection.draw(
            StatusTimeline(steps, expandsDetails: false).frame(width: 300),
            in: family,
            direction: direction
        )
        let oldest = try #require(whole.rows(showing: ComponentDirection.blue).last)
        let newest = try #require(whole.rows(showing: ComponentDirection.red).first)
        #expect(oldest < newest, "\(family), \(direction): oldest first")
    }

    @Test(
        "Collapsed, Show All and a step in each script stay inside the timeline at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            StatusTimeline(
                Self.steps([.complete, .complete, .current], titles: [2: title]),
                expandsDetails: false,
                collapsedCount: 1
            )
        }
        try ComponentScripts.expectInside(
            StatusTimeline(Self.steps(Self.history), collapsedCount: 2),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
