import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AddressCardTests {
    static let home = PostalAddress(
        id: "home-1",
        label: "Home",
        recipientName: "Ada Lovelace",
        phoneNumber: SamplePhoneNumber.full,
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
            AddressCardLook.Part(text: SamplePhoneNumber.full, role: .secondary)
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
            offers: [.edit, .delete]
        )
        #expect(accessibility.element == .ignoringParts)
        let label = try #require(accessibility.spokenGivenLabel)
        #expect(label.hasPrefix("Home, Ada Lovelace, "), "\(label)")
        #expect(label.hasSuffix("Near the post office, \(SamplePhoneNumber.full)"), "\(label)")
        #expect(accessibility.value?.spokenEnglish == "Default, Delivers tomorrow")
        #expect(!accessibility.traits.contains(.isButton), "the card itself is read, not pressed")
        #expect(accessibility.activation == nil)
        #expect(accessibility.actions.map { $0.name.english } == ["Edit", "Delete"])
        #expect(accessibility.inputLabels.map(\.spokenEnglish) == ["Home"], "Voice Control answers to its name")
    }

    @Test("A card that offers nothing has no actions and nothing to activate; it answers to the recipient's name")
    func display() {
        let address = PostalAddress(id: "w", recipientName: "Grace Hopper", city: "Kolkata")
        let accessibility = AddressCardLook.accessibility(
            address,
            parts: AddressCardLook.parts(of: address),
            note: nil,
            offers: []
        )
        #expect(!accessibility.traits.contains(.isButton))
        #expect(accessibility.activation == nil)
        #expect(accessibility.actions.isEmpty)
        #expect(accessibility.value == nil)
        #expect(accessibility.inputLabels.map(\.spokenEnglish) == ["Grace Hopper"])
    }

    /// The card's menu takes the keyboard's focus ring and taps over the minimum area, as every kit button's label does
    /// (``ButtonChromeLook/labelAccessibility``).
    @Test("A card that offers Edit or Delete draws its menu as a control; one that offers neither draws none")
    func controls() {
        let offering = AppliedAccessibilityReading.values(in: AddressCard(Self.home, onEdit: {}, onDelete: {}))
        #expect(offering.contains(ButtonChromeLook.labelAccessibility), "the menu")
        let plain = AppliedAccessibilityReading.values(in: AddressCard(Self.home))
        #expect(!plain.contains(ButtonChromeLook.labelAccessibility), "no menu where there's nothing in it")
    }

    /// Choosing an address is the ``ChoiceGroup``'s: before, the card was also a button of its own, with its own chosen
    /// look, and the two ways to choose an address drifted apart.
    @Test(
        "In a choice group's row the card is the row's words: the row is the one button, and the card adds no menu"
    )
    func inChoiceRow() throws {
        let work = PostalAddress(id: "work-1", label: "Work", city: "Kolkata")
        let chosen = HeldValue<String?>(Self.home.id)
        func group(_ card: @escaping (PostalAddress) -> AddressCard) -> some View {
            ChoiceGroup(String("Deliver to"), options: [Self.home, work], selection: chosen.binding) { address in
                card(address)
            }
            .frame(width: 320)
        }
        let drawn = DrawnAccessibility(group { AddressCard($0, onEdit: {}, onDelete: {}) })
        let words = AddressCardLook.accessibility(
            Self.home,
            parts: AddressCardLook.parts(of: Self.home),
            note: nil,
            offers: []
        )
        #expect(drawn.applied.contains(words), "the card's words, with no actions of its own")
        #expect(drawn.applied.allSatisfy { $0.actions.isEmpty }, "Edit is the row accessory's to give")
        #expect(drawn.applied.contains(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true)))
        let controls = drawn.applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count
        let plain = AppliedAccessibilityReading.values(in: group { AddressCard($0) })
        #expect(controls == plain.filter { $0 == ButtonChromeLook.labelAccessibility }.count, "no menu in a row")
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(1) }
        #expect(chosen.value == work.id)
    }

    @Test("Edit and delete write that they were asked, and run what the app gave; never the address")
    func logs() {
        let log = ComponentLog()
        let events = AddressCardEvents(log: log.log)
        var ran: [String] = []
        AddressCardLook.run(.edit, events: events) { ran.append("edit") }
        AddressCardLook.run(.delete, events: events) { ran.append("delete") }
        AddressCardLook.run(.edit, events: events, handler: nil)
        #expect(ran == ["edit", "delete"])
        #expect(log.written == [
            Written(.info, "editTapped"),
            Written(.info, "deleteTapped")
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
            AddressCard(address, onEdit: {}, onDelete: {}),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
