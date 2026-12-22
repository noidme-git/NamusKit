import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A rail of choices beside the pane that shows the chosen one: where each part sits, at every text size and in
/// both directions, the pane's phases, what VoiceOver reads, and what it writes.
@MainActor
struct RailSplitTests {
    typealias Written = LogCoverageTests.Written

    /// An aisle of a shop, as an app's category.
    struct Aisle: Identifiable {
        let id: String
    }

    static func aisles(_ count: Int) -> [Aisle] {
        (0..<count).map { Aisle(id: "aisle-\($0)") }
    }

    /// A split of three aisles, the first chosen: each entry the red probe, the pane the blue one.
    static func split(phase: ContentPhase = .loaded, failure: Text? = nil, empty: Text? = nil) -> some View {
        RailSplit(
            items: aisles(3),
            selection: .constant("aisle-0"),
            phase: phase,
            empty: empty,
            failure: failure
        ) { _ in
            ComponentDirection.probe(ComponentDirection.red)
        } pane: { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 360, height: 400)
    }

    @Test("Each entry reads as a button, selected while it's chosen, with its place: \"3 of 12\"")
    func entryReading() {
        let chosen = RailSplitLook.entryAccessibility(index: 2, count: 12, isChosen: true)
        #expect(chosen.value?.spokenEnglish == "3 of 12")
        #expect(chosen.traits.contains(.isSelected))
        let other = RailSplitLook.entryAccessibility(index: 0, count: 12, isChosen: false)
        #expect(other.value?.spokenEnglish == "1 of 12")
        #expect(!other.traits.contains(.isSelected))
        let applied = AppliedAccessibilityReading.values(in: Self.split())
        #expect(applied.contains(chosen) == false, "three entries, not twelve")
        #expect(applied.contains(RailSplitLook.entryAccessibility(index: 0, count: 3, isChosen: true)))
        #expect(applied.contains(RailSplitLook.entryAccessibility(index: 2, count: 3, isChosen: false)))
    }

    @Test("A person's choice is written with its place, then the app's selection takes it, with the selection haptic")
    func choosing() {
        let log = ComponentLog()
        let events = RailSplitEvents(log: log.log)
        let selection = HeldValue("aisle-0")
        #expect(RailSplitLook.choose("aisle-2", at: 2, selection: selection.binding, events: events) == .selection)
        #expect(RailSplitLook.choose("aisle-2", at: 2, selection: selection.binding, events: events) == nil,
                "the chosen one again: nothing")
        #expect(selection.value == "aisle-2")
        #expect(log.written == [Written(.info, "chosen index=2")])
        #expect(log.sink.entries.allSatisfy { $0.category == RailSplitEvents.category })
    }

    @Test("The rail takes a quarter of the split, or the tokens' share, at most the theme's narrowest grid column")
    func railWidth() {
        let layout = Theme.Layout.standard
        let standard = RailSplitTokens()
        #expect(RailSplitLook.railWidth(in: 360, layout: layout, sizeClass: .compact, tokens: standard) == 90)
        #expect(RailSplitLook.railWidth(in: 1_024, layout: layout, sizeClass: .regular, tokens: standard) == 180)
        #expect(RailSplitLook.railWidth(in: 800, layout: layout, sizeClass: .compact, tokens: standard) == 144)
        #expect(RailSplitLook.railWidth(in: 0, layout: layout, sizeClass: nil, tokens: standard) == 72,
                "half a column before a width")
        #expect(RailSplitLook.railWidth(in: .infinity, layout: layout, sizeClass: nil, tokens: standard) == 72)
        let third = RailSplitTokens(railShare: 0.3)
        #expect(RailSplitLook.railWidth(in: 360, layout: layout, sizeClass: .compact, tokens: third) == 108)
        let tooMuch = RailSplitTokens(railShare: 3)
        #expect(RailSplitLook.railWidth(in: 360, layout: layout, sizeClass: .compact, tokens: tooMuch) == 144,
                "a share past the whole is kept to it, then capped at the narrowest column")
        let none = RailSplitTokens(railShare: -1)
        #expect(RailSplitLook.railWidth(in: 360, layout: layout, sizeClass: .compact, tokens: none) == 0)
    }

    @Test(
        "Once a person's choice shows its pane, VoiceOver moves to its \"Loading\" or the app's line; loaded, it stays",
        arguments: [
            (ContentPhase.loading, true, true, RailSplitLook.PaneFocus.loading as RailSplitLook.PaneFocus?),
            (.empty, true, false, .line),
            (.empty, false, true, nil),
            (.failed, false, true, .line),
            (.failed, true, false, nil),
            (.loaded, true, true, nil),
            (.offline(lastUpdated: nil), true, true, nil)
        ]
    )
    func paneFocus(phase: ContentPhase, hasEmpty: Bool, hasFailure: Bool, focus: RailSplitLook.PaneFocus?) {
        #expect(RailSplitLook.paneFocus(for: phase, hasEmpty: hasEmpty, hasFailure: hasFailure) == focus)
    }

    /// The move was spent as the chosen pane appeared, so where the app set its phase to loading from its own task
    /// after the choice, as the documentation's `phase: aisle.phase` does, VoiceOver never moved to Loading or the
    /// failure.
    @Test("A choice whose pane the app starts loading after it shows moves VoiceOver to Loading, then to its failure")
    func paneFocusAfterTheApp() {
        var request = RailSplitPaneFocusRequest()
        #expect(request.paneAppeared(in: .loading, hasEmpty: true, hasFailure: true) == nil, "no choice: no move")
        request.chose()
        #expect(request.paneAppeared(in: .loaded, hasEmpty: true, hasFailure: true) == nil, "the phase before it")
        #expect(request.phaseChanged(to: .loading, hasEmpty: true, hasFailure: true) == .loading)
        #expect(request.phaseChanged(to: .failed, hasEmpty: true, hasFailure: true) == .line, "where the load ends")
        #expect(request.phaseChanged(to: .loading, hasEmpty: true, hasFailure: true) == nil, "its load ended")
    }

    @Test("A choice whose pane loads as it shows moves VoiceOver to Loading, and, where the load fails, to its line")
    func paneFocusAsItShows() {
        var request = RailSplitPaneFocusRequest()
        request.chose()
        #expect(request.paneAppeared(in: .loading, hasEmpty: true, hasFailure: true) == .loading)
        #expect(request.phaseChanged(to: .failed, hasEmpty: true, hasFailure: true) == .line)
        var loaded = RailSplitPaneFocusRequest()
        loaded.chose()
        #expect(loaded.paneAppeared(in: .loading, hasEmpty: true, hasFailure: true) == .loading)
        #expect(loaded.phaseChanged(to: .loaded, hasEmpty: true, hasFailure: true) == nil, "the app's parts: it stays")
        #expect(loaded.phaseChanged(to: .loading, hasEmpty: true, hasFailure: true) == nil, "a later load: no move")
        #expect(loaded.paneAppeared(in: .loading, hasEmpty: true, hasFailure: true) == nil, "shown again: no move")
    }

    @Test("Drawn with a failed pane, it writes so at warning, with the chosen one's place, once; loaded, nothing")
    func paneFailedWritten() {
        let log = ComponentLog()
        let failed = Self.split(phase: .failed, failure: Text(verbatim: "Couldn't load this aisle"))
        let stage = Stage(failed.log(log.log))
        stage.show(failed.log(log.log))
        let own = log.sink.entries.filter { $0.category == RailSplitEvents.category }
        #expect(own.map(Written.init) == [Written(.warning, "paneFailed index=0")])
        let loaded = ComponentLog()
        _ = Stage(Self.split().log(loaded.log))
        #expect(loaded.sink.entries.allSatisfy { $0.category != RailSplitEvents.category })
    }

    @Test("Try Again is written, then runs the app's retry")
    func retry() {
        let log = ComponentLog()
        var retried = 0
        RailSplitLook.retry(events: RailSplitEvents(log: log.log)) { retried += 1 }
        #expect(retried == 1)
        #expect(log.written == [Written(.info, "retryTapped")])
    }

    @Test(
        "The rail sits at the leading edge with the pane after it; at accessibility sizes, chips over the pane",
        arguments: ComponentDirection.directions
    )
    func placement(direction: LayoutDirection) throws {
        let standard = try ComponentDirection.draw(Self.split(), in: .solid, direction: direction)
        let beside = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: standard,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(beside == .after, "\(direction)")
        let large = try ComponentDirection.draw(
            Self.split().environment(\.dynamicTypeSize, .accessibility3),
            in: .solid,
            direction: direction
        )
        let stacked = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: large,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        guard case .below = stacked else {
            Issue.record("the pane isn't under the chips: \(stacked), \(direction)")
            return
        }
    }

    @Test("Loading, the pane is placeholders read as one \"Loading\"; empty or failed, the app's line in its place")
    func phases() throws {
        let loading = try ComponentDirection.draw(Self.split(phase: .loading), in: .solid, direction: .leftToRight)
        #expect(loading.centreColumn(of: ComponentDirection.blue) == nil)
        let applied = AppliedAccessibilityReading.values(in: Self.split(phase: .loading))
        #expect(applied.contains(SkeletonAccessibility(isLoading: true).loading ?? .hidden))
        // The app's line is green, so a split that drew the pane, blue, in its place fails.
        let line = ComponentDirection.probe(InfoTemplateTests.green, squares: 2)
        for phase in [ContentPhase.empty, .failed] {
            let drawn = try ComponentDirection.draw(
                Self.split(phase: phase, failure: phase == .failed ? line : nil, empty: phase == .empty ? line : nil),
                in: .solid,
                direction: .leftToRight
            )
            #expect(drawn.centreColumn(of: InfoTemplateTests.green) != nil, "\(phase): the app's line")
            #expect(drawn.centreColumn(of: ComponentDirection.blue) == nil, "\(phase): no pane")
        }
        let offline = try ComponentDirection.draw(
            Self.split(phase: .offline(lastUpdated: nil)),
            in: .solid,
            direction: .leftToRight
        )
        #expect(offline.centreColumn(of: ComponentDirection.blue) != nil, "offline keeps the pane")
    }

    @Test(
        "Its entries, its pane and its failure line in Hindi, Tamil and Telugu show inside a narrow phone at any size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        for phase in [ContentPhase.loaded, .failed] {
            let split = RailSplit(
                items: Self.aisles(3),
                selection: .constant("aisle-1"),
                phase: phase,
                failure: Text(verbatim: sample.title),
                onRetry: {},
                entry: { _ in Label(sample.label, systemImage: "tag") },
                pane: { _ in Text(verbatim: sample.title) }
            )
            try ComponentScripts.expectInside(
                split.frame(height: 400),
                textSize: textSize,
                width: ComponentScripts.narrowWidth,
                "\(phase)"
            )
        }
    }
}
