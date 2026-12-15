import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ShipmentTimelineTests {
    typealias Written = LogCoverageTests.Written

    static let date = Date(timeIntervalSince1970: 1_796_000_000)
    static let attempt = Text(verbatim: "Delivery attempted. We'll try again tomorrow.")

    /// A parcel out for delivery after a failed attempt, which the carrier reported at the stage it's at.
    static let attempted = [
        ShipmentStage(ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: date, status: .complete)),
        ShipmentStage(
            ProgressStep(id: "out", title: Text(verbatim: "Out for delivery"), date: date, status: .current),
            exception: attempt
        ),
        ShipmentStage(ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), status: .upcoming))
    ]

    /// The same parcel delivered the day after: the attempt is behind it.
    static let delivered = [
        ShipmentStage(ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: date, status: .complete)),
        ShipmentStage(
            ProgressStep(id: "out", title: Text(verbatim: "Out for delivery"), date: date, status: .complete),
            exception: attempt
        ),
        ShipmentStage(ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), date: date, status: .complete))
    ]

    static func timeline(_ stages: [ShipmentStage], onHelp: (() -> Void)? = {}) -> some View {
        ShipmentTimeline(stages, arrival: Text(verbatim: "Arriving tomorrow"), onHelp: onHelp)
            .frame(width: 360)
    }

    @Test("The problem shown is the exception at the latest stage reached, with its place; one passed since isn't")
    func problem() {
        #expect(ShipmentTimelineLook.problem(in: Self.attempted) == .init(index: 1, words: Self.attempt))
        #expect(ShipmentTimelineLook.problem(in: Self.delivered) == nil)
        #expect(ShipmentTimelineLook.problem(in: []) == nil)
        let unreached = Self.attempted.map { stage in
            var step = stage.step
            step.status = .upcoming
            return ShipmentStage(step, exception: stage.exception)
        }
        #expect(ShipmentTimelineLook.problem(in: unreached) == nil)
    }

    @Test("A problem is written once as it shows, a warning with its stage's number and never its words")
    func problemShown() {
        let log = ComponentLog()
        let stage = Stage(Self.timeline(Self.attempted).log(log.log))
        stage.show(Self.timeline(Self.attempted).log(log.log))
        stage.show(Self.timeline(Self.delivered).log(log.log))
        let own = log.sink.entries.filter { $0.category == ShipmentTimelineEvents.category }
        #expect(own.map(\.message) == ["problemShown stage=2"])
        #expect(own.allSatisfy { $0.level == .warning })
        #expect(!log.written.contains { $0.message.contains("attempted") || $0.message.contains("Arriving") })
    }

    @Test("Help is named \"Need help?\"; a tap runs the app's action and is written at info")
    func help() {
        #expect(String(localized: ShipmentTimelineLook.helpTitle) == "Need help?")
        let log = ComponentLog()
        var asked = 0
        ShipmentTimelineLook.help(events: ShipmentTimelineEvents(log: log.log)) { asked += 1 }
        #expect(asked == 1)
        #expect(log.written == [Written(.info, "helpTapped")])
        #expect(log.sink.entries.allSatisfy { $0.category == ShipmentTimelineEvents.category })
    }

    @Test("VoiceOver reads the arrival as a heading, the problem, then the stages as the timeline's history")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.timeline(Self.attempted))
        #expect(applied.contains(ShipmentTimelineLook.arrivalAccessibility))
        #expect(applied.contains(StatusTimelineLook.accessibility))
        #expect(ShipmentTimelineLook.arrivalAccessibility.traits == .isHeader)
        let quiet = AppliedAccessibilityReading.values(in: Self.timeline(Self.delivered, onHelp: nil))
        #expect(quiet.contains(StatusTimelineLook.accessibility))
    }

    @Test("Drawing it again writes nothing while no problem shows")
    func silentWithoutProblem() {
        let log = ComponentLog()
        let stage = Stage(Self.timeline(Self.delivered).log(log.log))
        stage.show(Self.timeline(Self.delivered).log(log.log))
        #expect(log.sink.entries.filter { $0.category == ShipmentTimelineEvents.category }.isEmpty)
    }

    @Test(
        "The arrival starts at the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: ShipmentTimeline(Self.attempted, arrival: ComponentDirection.probe(ComponentDirection.red))
                .frame(width: 360),
            family: family,
            direction: direction
        )
    }

    @Test(
        "The arrival in each script shows whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { arrival in
            ShipmentTimeline(Self.attempted, arrival: arrival) {}
        }
    }

    @Test("Its spacing and its items' side come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ShipmentTimelineMetrics(ShipmentTimelineTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.medium)
        #expect(standard.itemSide == theme.sizes.controlSide(.regular))
        let custom = ShipmentTimelineMetrics(ShipmentTimelineTokens(spacing: 6, itemSide: 40), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.itemSide == TokenSafety.length((40 * theme.density.scale).rounded()))
    }
}
