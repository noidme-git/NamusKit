import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AddressCardTests {
    static let home = PostalAddress(
        id: "home-1",
        label: "Home",
        recipientName: "Ada Lovelace",
        phoneNumber: "+91 90000 00000",
        lines: ["Flat 4B", "", "2nd Cross Road"],
        landmark: "Near the post office",
        city: "Bengaluru",
        region: "Karnataka",
        postalCode: "560001",
        countryCode: "IN",
        isDefault: true
    )

    @Test("The recipient leads, the postal lines follow as the country writes them, then the landmark and the phone")
    func parts() throws {
        let parts = AddressCardLook.parts(of: Self.home)
        #expect(parts.first == AddressCardLook.Part(text: "Ada Lovelace", role: .headline))
        #expect(parts.suffix(2) == [
            AddressCardLook.Part(text: "Near the post office", role: .secondary),
            AddressCardLook.Part(text: "+91 90000 00000", role: .secondary)
        ])
        let postal = parts.dropFirst().dropLast(2).map(\.text).joined(separator: "\n")
        for part in ["Flat 4B", "2nd Cross Road", "Bengaluru", "560001"] {
            #expect(postal.contains(part), "\(postal)")
        }
        #expect(parts.allSatisfy { !$0.text.isEmpty }, "empty parts are left out")
        let street = try #require(parts.firstIndex { $0.text.contains("Flat 4B") })
        let city = try #require(parts.firstIndex { $0.text.contains("Bengaluru") })
        #expect(street < city)
    }

    @Test("An address with only some parts shows only those")
    func sparse() {
        let parts = AddressCardLook.parts(of: PostalAddress(id: "w", city: "Kolkata"))
        #expect(parts.map(\.text) == ["Kolkata"])
    }

    @Test("VoiceOver reads one element: the name and parts, then \"Default\" and the note, with Edit and Delete")
    func spokenWords() throws {
        let accessibility = AddressCardLook.accessibility(
            Self.home,
            parts: AddressCardLook.parts(of: Self.home),
            note: Text(verbatim: "Delivers tomorrow"),
            choice: .available(isSelected: true),
            offers: [.edit, .delete]
        )
        #expect(accessibility.element == .ignoringParts)
        let label = try #require(accessibility.spokenGivenLabel)
        #expect(label.hasPrefix("Home, Ada Lovelace, "), "\(label)")
        #expect(label.hasSuffix("Near the post office, +91 90000 00000"), "\(label)")
        #expect(accessibility.value?.spokenEnglish == "Default, Delivers tomorrow")
        #expect(accessibility.traits.contains(.isButton))
        #expect(accessibility.traits.contains(.isSelected))
        #expect(accessibility.activation == ViewAccessibility.ActionValue(AddressCardLook.Action.select))
        #expect(accessibility.actions.map { $0.name.english } == ["Edit", "Delete"])
        #expect(accessibility.inputLabels.map(\.spokenEnglish) == ["Home"], "Voice Control answers to its name")
    }

    @Test("A card that can't be chosen is no button and has nothing to activate; it answers to the recipient's name")
    func display() {
        let address = PostalAddress(id: "w", recipientName: "Grace Hopper", city: "Kolkata")
        let accessibility = AddressCardLook.accessibility(
            address,
            parts: AddressCardLook.parts(of: address),
            note: nil,
            choice: .notChosen,
            offers: []
        )
        #expect(!accessibility.traits.contains(.isButton))
        #expect(accessibility.activation == nil)
        #expect(accessibility.actions.isEmpty)
        #expect(accessibility.value == nil)
        #expect(accessibility.inputLabels.map(\.spokenEnglish) == ["Grace Hopper"])
    }

    /// A disabled card's "dimmed" was lost under the card's own words, so nothing said it couldn't be chosen.
    @Test("A card people would choose but can't use here reads \"Unavailable\", with or without a note, and no button")
    func unavailable() {
        let address = PostalAddress(id: "w", label: "Work", city: "Kolkata", isDefault: true)
        func reading(note: Text?) -> ViewAccessibility {
            AddressCardLook.accessibility(
                address,
                parts: AddressCardLook.parts(of: address),
                note: note,
                choice: .unavailable(isSelected: false),
                offers: [.edit]
            )
        }
        #expect(reading(note: nil).value?.spokenEnglish == "Default, Unavailable")
        let noted = reading(note: Text(verbatim: "Doesn't deliver here"))
        #expect(noted.value?.spokenEnglish == "Default, Unavailable, Doesn't deliver here")
        #expect(!noted.traits.contains(.isButton))
        #expect(noted.activation == nil, "nothing to choose")
        #expect(noted.actions.map { $0.name.english } == ["Edit"], "it can still be edited")
        let available = AddressCardLook.Choice(isSelectable: true, isAvailable: true, isSelected: false)
        #expect(AddressCardLook.Choice(isSelectable: true, isAvailable: false, isSelected: false) == .unavailable(
            isSelected: false
        ))
        #expect(available == .available(isSelected: false))
    }

    /// A card with no `onSelect` heard as selected showed nothing selected: VoiceOver and sight disagreed.
    @Test("A card people don't choose is never selected, drawn or heard, whatever the app passes")
    func notChosenIsNeverSelected() {
        let choice = AddressCardLook.Choice(isSelectable: false, isAvailable: true, isSelected: true)
        #expect(choice == .notChosen)
        #expect(!choice.isSelected)
        let accessibility = AddressCardLook.accessibility(
            Self.home,
            parts: AddressCardLook.parts(of: Self.home),
            note: nil,
            choice: choice,
            offers: []
        )
        #expect(!accessibility.traits.contains(.isSelected))
        #expect(AddressCardLook.Choice(isSelectable: true, isAvailable: false, isSelected: true).isSelected)
    }

    /// The card's button and its menu each take the keyboard's focus ring and taps over the minimum area, as every kit
    /// button's label does (``ButtonChromeLook/labelAccessibility``).
    @Test("A card people choose and its menu are both controls; a card people don't choose keeps its menu one")
    func controls() {
        let chosen = AddressCard(Self.home, onSelect: {}, onEdit: {})
        let applied = AppliedAccessibilityReading.values(in: chosen)
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 2, "the card and its menu")
        let shown = AddressCard(Self.home, onEdit: {}, onDelete: {})
        let menuOnly = AppliedAccessibilityReading.values(in: shown)
        #expect(menuOnly.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 1, "the menu")
    }

    @Test("An address that can't be used here has its note in the warning tone, unless the tokens give another")
    func noteTone() {
        #expect(AddressCardLook.noteLook(isAvailable: false, tokens: AddressCardTokens()).coloring == .tone(.warning))
        let danger = AddressCardLook.noteLook(isAvailable: false, tokens: AddressCardTokens(noteTone: .danger))
        #expect(danger.coloring == .tone(.danger))
        #expect(AddressCardLook.noteLook(isAvailable: true, tokens: AddressCardTokens()).coloring == .secondary)
    }

    @Test("Choosing writes the identifier only redacted; edit and delete write that they were asked; never the address")
    func logs() {
        let log = ComponentLog()
        let events = AddressCardEvents(log: log.log)
        var ran: [String] = []
        AddressCardLook.run(.select, id: Self.home.id, events: events) { ran.append("select") }
        AddressCardLook.run(.edit, id: Self.home.id, events: events) { ran.append("edit") }
        AddressCardLook.run(.delete, id: Self.home.id, events: events) { ran.append("delete") }
        AddressCardLook.run(.edit, id: Self.home.id, events: events, handler: nil)
        #expect(ran == ["select", "edit", "delete"])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "selected id=<redacted>"),
            LogCoverageTests.Written(.info, "editTapped"),
            LogCoverageTests.Written(.info, "deleteTapped")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("home-1") && !$0.message.contains("Bengaluru") })
    }

    @Test(
        "The note sits at the leading edge, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingNote(family: Theme.Family, direction: LayoutDirection) throws {
        let card = AddressCard(
            PostalAddress(id: "w", city: "Kolkata"),
            note: ComponentDirection.probe(ComponentDirection.red),
            onSelect: {},
            onEdit: {}
        )
        .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
    }

    @Test(
        "An address in Hindi, Tamil and Telugu shows inside the card on a narrow phone at the largest text size",
        arguments: ScriptSample.all
    )
    func scripts(sample: ScriptSample) throws {
        let address = PostalAddress(
            id: "s",
            label: sample.label,
            recipientName: sample.name,
            lines: [sample.title],
            city: sample.label,
            countryCode: "IN",
            isDefault: true
        )
        try ComponentScripts.expectInside(
            AddressCard(address, onSelect: {}, onEdit: {}, onDelete: {}),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
