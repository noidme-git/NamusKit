import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An address card with the app's own menu items after Edit and Delete, and the delivery instructions the person
/// gave: what VoiceOver offers and reads, what each item runs and writes, and where the instructions are drawn.
@MainActor
struct AddressCardMenuTests {
    static let home = PostalAddress(
        id: "home-1",
        label: "Home",
        recipientName: "Ada Lovelace",
        lines: ["Flat 4B"],
        city: "Bengaluru",
        postalCode: "560001",
        countryCode: "IN",
        instructions: "Leave it with the guard",
        isDefault: true
    )

    /// The app's two items, each writing its name to `runs` when chosen.
    static func items(_ runs: MenuRuns) -> [MenuAction] {
        [
            MenuAction(id: "default", String("Set as default"), systemImage: "star") { runs.names.append("default") },
            MenuAction(id: "share", String("Share"), systemImage: "square.and.arrow.up") { runs.names.append("share") }
        ]
    }

    @Test("VoiceOver offers the app's items after Edit and Delete, each under its title")
    func actions() {
        let accessibility = AddressCardLook.accessibility(
            Self.home,
            parts: AddressCardLook.parts(of: Self.home),
            note: nil,
            offers: [.edit, .delete],
            menuItems: Self.items(MenuRuns())
        )
        #expect(accessibility.actions.map(\.name.spokenEnglish) == ["Edit", "Delete", "Set as default", "Share"])
        let share = ViewAccessibility.ActionValue(AddressCardLook.Action.menuItem("share"))
        #expect(accessibility.actions.last?.action == share)
    }

    @Test("Choosing an item runs it and writes its place in the menu, never its words or the address")
    func choosing() throws {
        let runs = MenuRuns()
        let log = ComponentLog()
        let card = AddressCard(Self.home, onEdit: {}, onDelete: {}, menuItems: Self.items(runs)).log(log.log)
        let drawn = DrawnAccessibility(card)
        try drawn.performAction(named: "Share")
        try drawn.performAction(named: "Set as default")
        #expect(runs.names == ["share", "default"])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "menuItemChosen index=1"),
            LogCoverageTests.Written(.info, "menuItemChosen index=0")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == AddressCardEvents.category })
        for words in ["Share", "share", "Bengaluru", "home-1", "guard"] {
            #expect(log.sink.entries.allSatisfy { !$0.message.contains(words) }, "\(words)")
        }
    }

    @Test("An item the menu no longer holds runs nothing and writes nothing")
    func staleItem() {
        let runs = MenuRuns()
        let log = ComponentLog()
        AddressCardLook.run(
            .menuItem("gone"),
            events: AddressCardEvents(log: log.log),
            menuItems: Self.items(runs)
        )
        #expect(runs.names.isEmpty)
        #expect(log.sink.entries.isEmpty)
    }

    @Test("A card with only the app's items still has its menu; in a choice group's row it offers none of them")
    func menuAndRow() {
        let items = Self.items(MenuRuns())
        let offering = AppliedAccessibilityReading.values(in: AddressCard(Self.home, menuItems: items))
        #expect(offering.contains(ButtonChromeLook.labelAccessibility), "the menu")
        let inRow = AppliedAccessibilityReading.values(
            in: AddressCard(Self.home, menuItems: items).environment(\.isChoiceRowContent, true)
        )
        #expect(inRow.allSatisfy { $0.actions.isEmpty })
        #expect(!inRow.contains(ButtonChromeLook.labelAccessibility), "no menu in a row")
    }

    @Test("VoiceOver reads the instructions last, after \"Default\" and the note")
    func instructionsReadLast() {
        let accessibility = AddressCardLook.accessibility(
            Self.home,
            parts: AddressCardLook.parts(of: Self.home),
            note: Text(verbatim: "Delivers tomorrow"),
            offers: []
        )
        #expect(accessibility.value?.spokenEnglish == "Default, Delivers tomorrow, Leave it with the guard")
        let withoutDefault = PostalAddress(id: "w", city: "Kolkata", instructions: "Ring twice")
        let plain = AddressCardLook.accessibility(
            withoutDefault,
            parts: AddressCardLook.parts(of: withoutDefault),
            note: nil,
            offers: []
        )
        #expect(plain.value?.spokenEnglish == "Ring twice")
    }

    /// The words are the person's, so no probe colours them; the card's own lines are tested to lead in
    /// ``AddressCardTests``, and the instructions sit in the same column, last.
    @Test(
        "The instructions take a line of their own on the card, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func instructionsDrawn(family: Theme.Family, direction: LayoutDirection) throws {
        let without = PostalAddress(id: "w", city: "Kolkata", countryCode: "IN")
        let with = PostalAddress(id: "w", city: "Kolkata", countryCode: "IN", instructions: "Ring twice, then call")
        func draw(_ address: PostalAddress) throws -> Pixels {
            try ComponentDirection.draw(AddressCard(address).frame(width: 300), in: family, direction: direction)
        }
        #expect(try draw(with).height > draw(without).height, "\(family), \(direction)")
        #expect(AddressCardLook.instructionsLook.role == .caption)
    }

    @Test(
        "Instructions in Hindi, Tamil and Telugu show inside the card on a narrow phone at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let address = PostalAddress(id: "s", city: sample.label, countryCode: "IN", instructions: sample.title)
        try ComponentScripts.expectInside(
            AddressCard(address, onEdit: {}, menuItems: Self.items(MenuRuns())),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
