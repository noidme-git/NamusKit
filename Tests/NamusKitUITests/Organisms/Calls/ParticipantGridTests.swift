import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The people in a call: how the grid arranges them by how many there are, who's focused and how much room it has,
/// which tiles show and in what order, what a tap and a move of your own tile do and write, and how it draws.
@MainActor
struct ParticipantGridTests {
    /// A person in a call, as an app's model lists them.
    struct Person: Identifiable {
        let id: String
        let name: String
    }

    static let you = Person(id: "you", name: "You")
    static let others = ["Asha", "Ravi", "Meena", "Arjun", "Divya"].map { Person(id: $0, name: $0) }

    /// A grid of `count` other people, with you, drawn as plain tiles; people can focus where `focused` is given.
    static func grid(
        _ count: Int,
        you: Person? = you,
        focused: Binding<String?>? = .constant(nil),
        corner: Binding<ScreenCorner>? = .constant(.bottomTrailing)
    ) -> some View {
        ParticipantGrid(Array(others.prefix(count)), you: you, focused: focused, yourCorner: corner) { person in
            ParticipantTile(person.name)
        }
    }

    /// What a phone's grid shows of `others` and you, with `focused` large.
    static func plan(_ others: [String], focused: String? = nil) -> ParticipantGridPlan<String> {
        ParticipantGridLook.plan(others: others, you: "you", focused: focused, capacity: 4, stripCapacity: 4)
    }

    @Test("One other person is one to one, focused or not; more, a grid, or the one focused large over the rest")
    func arrangement() {
        #expect(ParticipantGridLook.arrangement(others: 1, isFocused: false) == .oneToOne)
        #expect(ParticipantGridLook.arrangement(others: 1, isFocused: true) == .oneToOne, "no one else to show small")
        #expect(ParticipantGridLook.arrangement(others: 2, isFocused: false) == .grid)
        #expect(ParticipantGridLook.arrangement(others: 5, isFocused: false) == .grid)
        #expect(ParticipantGridLook.arrangement(others: 3, isFocused: true) == .focused)
        #expect(ParticipantGridLook.arrangement(others: 0, isFocused: false) == .grid, "you alone")
        #expect(ParticipantGridLook.arrangement(others: 0, isFocused: true) == .grid, "you alone")
    }

    @Test("Each place is a person's own: as someone leaves or someone is focused, the others keep theirs")
    func placesByPerson() {
        #expect(Self.plan(["A", "B", "C"]).slots == [.participant("A"), .participant("B"), .participant("C"), .you])
        #expect(Self.plan(["B", "C"]).slots == [.participant("B"), .participant("C"), .you])
        let focused = Self.plan(["B", "C", "D"], focused: "C")
        #expect(focused.arrangement == .focused)
        #expect(focused.slots == [.participant("C"), .participant("B"), .participant("D"), .you])
        #expect(Self.plan(["B", "C"], focused: "you").slots == [.you, .participant("B"), .participant("C")])
        #expect(Self.plan(["A", "A", "B"]).slots == [.participant("A"), .participant("B"), .you], "listed twice")
        #expect(Self.plan(["B", "C"], focused: "Zoe").arrangement == .grid, "someone not on the call")
    }

    @Test("One to one never shows anyone large: the other person fills the space and your tile keeps its corner")
    func oneToOneIsNeverFocused() {
        for focused in ["A", "you"] {
            let plan = Self.plan(["A"], focused: focused)
            #expect(plan.arrangement == .oneToOne, "\(focused)")
            #expect(plan.slots == [.participant("A"), .you], "\(focused)")
        }
    }

    @Test("The tiles go in the app's order with you last; past the room, a count takes the last place before you")
    func slots() {
        let five = ["A", "B", "C", "D", "E"]
        #expect(ParticipantGridLook.slots(["A", "B", "C"], hasYou: true, capacity: 4) == [
            .participant("A"), .participant("B"), .participant("C"), .you
        ])
        #expect(ParticipantGridLook.slots(five, hasYou: true, capacity: 4) == [
            .participant("A"), .participant("B"), .overflow, .you
        ])
        #expect(Self.plan(five).overflowCount == 3)
        #expect(ParticipantGridLook.slots(five, hasYou: false, capacity: 4) == [
            .participant("A"), .participant("B"), .participant("C"), .overflow
        ])
        let two = ParticipantGridLook.slots(["A", "B"], hasYou: false, capacity: 4)
        #expect(two == [.participant("A"), .participant("B")])
        #expect(ParticipantGridLook.slots([String](), hasYou: true, capacity: 3) == [.you])
        // Focused, the count stands for the people with no room in the row under the one shown large.
        let focused = Self.plan(five, focused: "C")
        #expect(focused.slots == [.participant("C"), .participant("A"), .participant("B"), .overflow, .you])
        #expect(focused.overflowCount == 2)
    }

    @Test("A tap focuses a person, by their place, and a tap on the one focused shows everyone again")
    func focusing() {
        let log = ComponentLog()
        let events = ParticipantGridEvents(log: log.log)
        let focused = HeldValue<String?>(nil)
        ParticipantGridLook.tap("Ravi", at: 1, focused: focused.binding, events: events)
        #expect(focused.value == "Ravi")
        ParticipantGridLook.tap("Asha", at: 0, focused: focused.binding, events: events)
        #expect(focused.value == "Asha")
        ParticipantGridLook.tap("Asha", at: 0, focused: focused.binding, events: events)
        #expect(focused.value == nil)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "pinned index=1"),
            LogCoverageTests.Written(.info, "pinned index=0"),
            LogCoverageTests.Written(.info, "unpinned")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.participant-grid" })
    }

    @Test("Where people can focus, activating a tile shows that person large, as a tap does, and writes it")
    func activatingFocuses() throws {
        let log = ComponentLog()
        let focused = HeldValue<String?>(nil)
        let drawn = DrawnAccessibility(
            Self.grid(3, focused: focused.binding).frame(width: 360, height: 640).log(log.log)
        )
        try drawn.activate { $0 == ParticipantGridLook.tileAccessibility(isFocused: false) }
        #expect(focused.value == "Asha")
        #expect(log.written.contains(LogCoverageTests.Written(.info, "pinned index=0")))
        // The app's state holds the focus: the grid drawn from it shows Asha large, read as focused.
        let shown = DrawnAccessibility(Self.grid(3, focused: focused.binding).frame(width: 360, height: 640))
        #expect(shown.applied.contains(ParticipantGridLook.tileAccessibility(isFocused: true)))
    }

    @Test("One to one, no tile takes a tap or offers to show anyone large; your tile offers its moves to other corners")
    func oneToOneTakesNoTaps() {
        let drawn = DrawnAccessibility(Self.grid(1).frame(width: 360, height: 640))
        #expect(!drawn.applied.contains { $0.hint != nil })
        #expect(drawn.applied.contains(ParticipantGridLook.plainTileAccessibility(isFocusing: true)))
        let moves = CornerSnap.accessibility(resting: .bottomTrailing, allowed: .all, layoutDirection: .leftToRight)
        #expect(drawn.applied.contains(moves))
        #expect(throws: (any Error).self) { try drawn.activate() }
    }

    @Test("Without focused, the tiles take no taps and read as the app made them, so a tap anywhere is the screen's")
    func focusingIsOptional() {
        let drawn = DrawnAccessibility(Self.grid(3, focused: nil).frame(width: 360, height: 640))
        #expect(!drawn.applied.contains { $0.hint != nil || $0.activation != nil })
        #expect(drawn.applied.contains(ParticipantGridLook.plainTileAccessibility(isFocusing: false)))
        #expect(throws: (any Error).self) { try drawn.activate() }
    }

    @Test("A person's tile keeps its state, the app's view and all, as people join and leave and as someone is focused")
    func tilesKeepTheirState() {
        let memory = TileMemory()
        func grid(_ names: [String], focused: String?) -> some View {
            ParticipantGrid(names.map { Person(id: $0, name: $0) }, you: Self.you, focused: .constant(focused)) {
                RememberingTile(id: $0.id, memory: memory)
            }
            .frame(width: 360, height: 640)
        }
        let stage = Stage(grid(["Asha"], focused: nil))
        #expect(memory.appeared.sorted() == ["Asha", "you"])
        // Two more join a one-to-one call: your tile leaves its corner for its place in the grid, and stays yours.
        stage.show(grid(["Asha", "Ravi", "Meena"], focused: nil))
        #expect(memory.appeared.sorted() == ["Asha", "Meena", "Ravi", "you"])
        stage.show(grid(["Ravi", "Meena"], focused: nil))
        stage.show(grid(["Ravi", "Meena"], focused: "Meena"))
        stage.show(grid(["Ravi", "Meena"], focused: nil))
        #expect(memory.appeared.sorted() == ["Asha", "Meena", "Ravi", "you"], "no tile was made again")
        #expect(memory.shownForSomeoneElse.isEmpty)
    }

    @Test("It writes its arrangement as it appears and changes, and where your tile moves; never a name")
    func logs() {
        let log = ComponentLog()
        let stage = Stage(Self.grid(1, corner: .constant(.bottomTrailing)).log(log.log))
        stage.show(Self.grid(1, corner: .constant(.topLeading)).log(log.log))
        stage.show(Self.grid(3, corner: .constant(.topLeading)).log(log.log))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "layout count=2 arrangement=oneToOne"),
            LogCoverageTests.Written(.info, "selfMoved corner=topLeading"),
            LogCoverageTests.Written(.debug, "layout count=4 arrangement=grid")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("Asha") })
    }

    @Test("Given no corner, your tile keeps the corner a person moves it to, and writes it")
    func ownCorner() async throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.grid(1, corner: nil).frame(width: 360, height: 640).log(log.log))
        // A drag that settles writes the same corner as this action, which a test can run where it can't drag.
        try drawn.performAction(named: "Move to top left")
        let moved = CornerSnap.accessibility(resting: .topLeading, allowed: .all, layoutDirection: .leftToRight)
        // The move runs in the theme's motion, which the next updates apply.
        for _ in 0..<20 where !drawn.applied.contains(moved) {
            await Task.yield()
            drawn.redraw()
        }
        #expect(drawn.applied.contains(moved))
        #expect(log.written.contains(LogCoverageTests.Written(.info, "selfMoved corner=topLeading")))
    }

    @Test("A tile that focuses is a button saying whether it's focused; the count reads how many more people there are")
    func words() {
        let tile = ParticipantGridLook.tileAccessibility(isFocused: false)
        #expect(tile.traits == .isButton)
        #expect(tile.element == .combined)
        #expect(tile.activation == ViewAccessibility.ActionValue(ParticipantGridAction.tap))
        #expect(AccessibilityWords(tile).hint == "Shows this person large")
        let focused = ParticipantGridLook.tileAccessibility(isFocused: true)
        #expect(focused.traits == [.isButton, .isSelected])
        #expect(AccessibilityWords(focused).hint == "Shows everyone again")
        let overflow = AccessibilityWords(ParticipantGridLook.overflowAccessibility(3))
        #expect(overflow.label == "3 more people")
        let applied = AppliedAccessibilityReading.values(in: Self.grid(3).frame(width: 360, height: 640))
        #expect(applied.contains(ParticipantGridLook.tileAccessibility(isFocused: false)))
    }

    @Test(
        "In a wide space two people sit side by side, the first at the leading edge",
        arguments: ComponentDirection.directions
    )
    func wide(direction: LayoutDirection) throws {
        let pair = [Person(id: "first", name: "First"), Person(id: "second", name: "Second")]
        let grid = ParticipantGrid(pair) { person in
            Color(person.id == "first" ? ComponentDirection.red : ComponentDirection.blue)
        }
        .frame(width: 844, height: 390)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: grid,
            family: .solid,
            direction: direction
        )
    }

    @Test(
        "Every arrangement draws inside its frame, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for count in [1, 3, 5] {
            try ComponentDirection.expectDraws(
                Self.grid(count),
                width: 360,
                height: 640,
                family: family,
                direction: direction
            )
        }
        try ComponentDirection.expectDraws(
            Self.grid(4, focused: .constant("Ravi")),
            width: 360,
            height: 640,
            family: family,
            direction: direction
        )
    }

    @Test("Its spacing, your tile's size, the strip's height and its smallest tile come from its tokens and the theme")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ParticipantGridMetrics(ParticipantGridTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.yourWidth == (ParticipantGridTokens.standardYourWidth * theme.density.scale).rounded())
        #expect(standard.stripHeight == (ParticipantGridTokens.standardStripHeight * theme.density.scale).rounded())
        #expect(standard.minimumTileSide
            == (ParticipantGridTokens.standardMinimumTileSide * theme.density.scale).rounded())
        #expect(standard.yourSize == CGSize(width: standard.yourWidth, height: (standard.yourWidth * 4 / 3).rounded()))
        let custom = ParticipantGridMetrics(
            ParticipantGridTokens(spacing: 4, yourWidth: 120, minimumTileSide: 160),
            in: theme
        )
        #expect(custom.spacing == TokenSafety.densityLength(4, otherwise: theme.spacing.xSmall, in: theme))
        #expect(custom.yourWidth == (120 * theme.density.scale).rounded())
        #expect(custom.minimumTileSide == (160 * theme.density.scale).rounded())
        let overridden = ParticipantGridTokens(spacing: 2).overridden(by: ParticipantGridTokens(minimumTileSide: 200))
        #expect(overridden == ParticipantGridTokens(spacing: 2, minimumTileSide: 200))
    }
}

/// What the tiles of ``ParticipantGridTests/tilesKeepTheirState()`` saw: each time one appeared, for whom, and each
/// time one made for a person was shown for someone else.
@MainActor
private final class TileMemory {
    var appeared: [String] = []
    var shownForSomeoneElse: [String] = []
}

/// A tile that remembers, in state of its own, the person it was made for, and notes it each time it's shown for
/// someone else, as a tile kept by its place rather than its person would be.
private struct RememberingTile: View {
    let id: String
    let memory: TileMemory

    @State private var madeFor: String?

    var body: some View {
        Color.gray
            .onAppear {
                madeFor = madeFor ?? id
                memory.appeared.append(id)
            }
            .onChange(of: id) { _, id in
                if madeFor != id {
                    memory.shownForSomeoneElse.append(id)
                }
            }
    }
}
