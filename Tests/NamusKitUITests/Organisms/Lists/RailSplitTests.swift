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

    @Test("A person's choice is written with its place, then the app's selection takes it; the chosen one, nothing")
    func choosing() {
        let log = ComponentLog()
        let events = RailSplitEvents(log: log.log)
        let selection = HeldValue("aisle-0")
        RailSplitLook.choose("aisle-2", at: 2, selection: selection.binding, events: events)
        RailSplitLook.choose("aisle-2", at: 2, selection: selection.binding, events: events)
        #expect(selection.value == "aisle-2")
        #expect(log.written == [Written(.info, "chosen index=2")])
        #expect(log.sink.entries.allSatisfy { $0.category == RailSplitEvents.category })
    }

    @Test("At accessibility sizes a chip turns its entry on; turned off, the chosen one stays, as one is always chosen")
    func chipChoice() {
        let log = ComponentLog()
        let events = RailSplitEvents(log: log.log)
        let selection = HeldValue("aisle-0")
        let chosen = RailSplitLook.chipIsOn("aisle-0", at: 0, selection: selection.binding, events: events)
        let other = RailSplitLook.chipIsOn("aisle-1", at: 1, selection: selection.binding, events: events)
        #expect(chosen.wrappedValue && !other.wrappedValue)
        chosen.wrappedValue = false
        #expect(selection.value == "aisle-0")
        other.wrappedValue = true
        #expect(selection.value == "aisle-1")
        #expect(log.written == [Written(.info, "chosen index=1")])
    }

    @Test("The rail takes a quarter of the split, at most the theme's narrowest grid column")
    func railWidth() {
        let layout = Theme.Layout.standard
        #expect(RailSplitLook.railWidth(in: 360, layout: layout, sizeClass: .compact) == 90)
        #expect(RailSplitLook.railWidth(in: 1_024, layout: layout, sizeClass: .regular) == 180)
        #expect(RailSplitLook.railWidth(in: 800, layout: layout, sizeClass: .compact) == 144)
        #expect(RailSplitLook.railWidth(in: 0, layout: layout, sizeClass: nil) == 72, "half a column before a width")
        #expect(RailSplitLook.railWidth(in: .infinity, layout: layout, sizeClass: nil) == 72)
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
        let line = ComponentDirection.probe(ComponentDirection.blue, squares: 2)
        for phase in [ContentPhase.empty, .failed] {
            let drawn = try ComponentDirection.draw(
                Self.split(phase: phase, failure: phase == .failed ? line : nil, empty: phase == .empty ? line : nil),
                in: .solid,
                direction: .leftToRight
            )
            #expect(drawn.centreColumn(of: ComponentDirection.blue) != nil, "\(phase)")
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
