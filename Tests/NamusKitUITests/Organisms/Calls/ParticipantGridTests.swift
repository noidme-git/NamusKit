import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The people in a call: how the grid arranges them by how many there are and who's focused, which tiles show and in
/// what order, what a tap and a drag of your own tile do and write, and how it draws.
@MainActor
struct ParticipantGridTests {
    /// A person in a call, as an app's model lists them.
    struct Person: Identifiable {
        let id: String
        let name: String
    }

    static let you = Person(id: "you", name: "You")
    static let others = ["Asha", "Ravi", "Meena", "Arjun", "Divya"].map { Person(id: $0, name: $0) }

    /// A grid of `count` other people, with you, drawn as plain tiles.
    static func grid(
        _ count: Int,
        you: Person? = you,
        focused: Binding<String?> = .constant(nil),
        corner: Binding<ScreenCorner> = .constant(.bottomTrailing)
    ) -> some View {
        ParticipantGrid(Array(others.prefix(count)), you: you, focused: focused, yourCorner: corner) { person in
            ParticipantTile(person.name)
        }
    }

    @Test("One other person is one to one; up to four, a grid; with someone focused, they're large")
    func arrangement() {
        #expect(ParticipantGridLook.arrangement(others: 1, isFocused: false) == .oneToOne)
        #expect(ParticipantGridLook.arrangement(others: 2, isFocused: false) == .grid)
        #expect(ParticipantGridLook.arrangement(others: 5, isFocused: false) == .grid)
        #expect(ParticipantGridLook.arrangement(others: 3, isFocused: true) == .focused)
        #expect(ParticipantGridLook.arrangement(others: 0, isFocused: false) == .grid, "you alone")
    }

    @Test("The tiles go in the app's order with you last; past the space, a count takes the last place before you")
    func slots() {
        #expect(ParticipantGridLook.slots(others: 3, hasYou: true, capacity: 4) == [
            .participant(0), .participant(1), .participant(2), .you
        ])
        #expect(ParticipantGridLook.slots(others: 5, hasYou: true, capacity: 4) == [
            .participant(0), .participant(1), .overflow(3), .you
        ])
        #expect(ParticipantGridLook.slots(others: 5, hasYou: false, capacity: 4) == [
            .participant(0), .participant(1), .participant(2), .overflow(2)
        ])
        #expect(ParticipantGridLook.slots(others: 2, hasYou: false, capacity: 4) == [.participant(0), .participant(1)])
        #expect(ParticipantGridLook.slots(others: 0, hasYou: true, capacity: 3) == [.you])
    }

    @Test("Two tiles stack, three or four take two columns")
    func columns() {
        #expect(ParticipantGridLook.columns(tiles: 1) == 1)
        #expect(ParticipantGridLook.columns(tiles: 2) == 1)
        #expect(ParticipantGridLook.columns(tiles: 3) == 2)
        #expect(ParticipantGridLook.columns(tiles: 4) == 2)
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

    @Test("Each tile is a button that says it's focused; the count reads how many more people there are")
    func words() {
        let tile = ParticipantGridLook.tileAccessibility(isFocused: false)
        #expect(tile.traits == [])
        #expect(AccessibilityWords(tile).hint == "Shows this person large")
        let focused = ParticipantGridLook.tileAccessibility(isFocused: true)
        #expect(focused.traits == .isSelected)
        #expect(AccessibilityWords(focused).hint == "Shows everyone again")
        let overflow = AccessibilityWords(ParticipantGridLook.overflowAccessibility(3))
        #expect(overflow.label == "3 more people")
        let applied = AppliedAccessibilityReading.values(in: Self.grid(3).frame(width: 360, height: 640))
        #expect(applied.contains(ParticipantGridLook.tileAccessibility(isFocused: false)))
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

    @Test("Its spacing, your tile's width and the strip's height come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ParticipantGridMetrics(ParticipantGridTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.yourWidth == (ParticipantGridTokens.standardYourWidth * theme.density.scale).rounded())
        #expect(standard.stripHeight == (ParticipantGridTokens.standardStripHeight * theme.density.scale).rounded())
        let custom = ParticipantGridMetrics(ParticipantGridTokens(spacing: 4, yourWidth: 120), in: theme)
        #expect(custom.spacing == TokenSafety.densityLength(4, otherwise: theme.spacing.xSmall, in: theme))
        #expect(custom.yourWidth == (120 * theme.density.scale).rounded())
    }
}
