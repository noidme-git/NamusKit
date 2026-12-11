import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The place row and the shared contact's card.
@MainActor
struct ShareMoleculeTests {
    static let cafe = PlaceSummary(
        id: "store-17",
        name: Text(verbatim: "Corner Café"),
        address: Text(verbatim: "12 Market Road"),
        distance: Measurement(value: 240, unit: .meters),
        systemImage: "cup.and.saucer.fill"
    )

    // MARK: - Place row

    @Test("A place row is a button read by its words; Selected once chosen; Voice Control answers to the name alone")
    func placeWords() {
        let chosen = PlaceRowLook.accessibility(name: Self.cafe.name, isChosen: true)
        #expect(chosen.element == .asDrawn, "a button reads its label's words, name first")
        #expect(chosen.label == .own)
        #expect(chosen.traits.contains(.isSelected))
        #expect(chosen.inputLabels.map(\.spokenEnglish) == ["Corner Café"])
        #expect(!PlaceRowLook.accessibility(name: Self.cafe.name, isChosen: false).traits.contains(.isSelected))
        let applied = AppliedAccessibilityReading.values(in: PlaceRow(Self.cafe, index: 0, isChosen: true) {})
        #expect(applied.contains(chosen))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "the theme's focus ring, taps over the minimum")
        #expect(applied.contains(.hidden), "the place's symbol and the checkmark are left out")
    }

    @Test("The row fills the place's symbol, the kit's pin without one, and a location arrow for the person's own")
    func placeSymbols() {
        #expect(PlaceRowLook.symbol(of: Self.cafe, isCurrentLocation: false) == "cup.and.saucer.fill")
        let plain = PlaceSummary(id: "p", name: Text(verbatim: "Gate 2"))
        #expect(PlaceRowLook.symbol(of: plain, isCurrentLocation: false) == PlaceRowLook.pinSymbol)
        #expect(PlaceRowLook.symbol(of: Self.cafe, isCurrentLocation: true) == PlaceRowLook.currentLocationSymbol)
    }

    @Test("A tap is written at info by the row's index, never the place, then chooses it")
    func placeChoose() {
        let log = MoleculeLog()
        var chosen = 0
        PlaceRowLook.choose(index: 3, events: PlaceRowEvents(log: log.log)) { chosen += 1 }
        #expect(chosen == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen index=3")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("store-17") })
    }

    @Test(
        "The place's name follows its symbol and leads the row: mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func placeRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let place = PlaceSummary(id: "p", name: MoleculeDirection.probe(MoleculeDirection.red))
        let row = PlaceRow(place, index: 0, isChosen: true) {}.frame(width: 320)
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            isLeading: true,
            in: row,
            family: family,
            direction: direction
        )
    }

    @Test("A place row's tokens set its symbol's shape and tone and its space, over the theme's")
    func placeTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PlaceRowTokens()
        #expect(standard.resolvedIconShape == .circle)
        #expect(standard.resolvedIconTone == .accent)
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        let custom = standard.overridden(by: PlaceRowTokens(iconShape: .roundedSquare, iconTone: .success))
        #expect(custom.resolvedIconShape == .roundedSquare)
        #expect(custom.resolvedIconTone == .success)
        #expect(Theme.Components().names(differingFrom: Theme.Components(placeRow: custom)) == ["placeRow"])
    }

    // MARK: - Contact card

    @Test("A contact offers Message; someone else Message and Add; the person's own card nothing")
    func contactActions() {
        #expect(ContactCardLook.actions(for: .known) == [.message])
        #expect(ContactCardLook.actions(for: .unknown) == [.message, .add])
        #expect(ContactCardLook.actions(for: .you).isEmpty)
        #expect(String(localized: ContactCardLook.title(of: .message)) == "Message")
        #expect(String(localized: ContactCardLook.title(of: .add)) == "Add")
    }

    @Test("The card reads Contact, then the name, with its line or You; Voice Control answers to the name")
    func contactWords() {
        let card = ContactCardLook.openAccessibility(
            name: "Asha Rao",
            subtitle: Text(verbatim: "+91 98765 43210"),
            relation: .unknown
        )
        let words = AccessibilityWords(card)
        #expect(card.element == .ignoringParts)
        #expect(words.label == "Contact, Asha Rao")
        #expect(words.value == "+91 98765 43210")
        #expect(words.inputLabels == ["Asha Rao"])
        let mine = AccessibilityWords(ContactCardLook.openAccessibility(name: "Ada", subtitle: nil, relation: .you))
        #expect(mine.value == "You")
        let plain = ContactCardLook.openAccessibility(name: "Ravi", subtitle: nil, relation: .known)
        #expect(plain.value == nil)
    }

    @Test("Drawn, the card and each action take the focus ring; the person's own card has only the card's")
    func contactControls() {
        let unknown = ContactCard("Asha Rao", relation: .unknown) {} onAction: { _ in }
        let applied = AppliedAccessibilityReading.values(in: unknown.frame(width: 320))
        let named = ContactCardLook.openAccessibility(name: "Asha Rao", subtitle: nil, relation: .unknown)
        #expect(applied.contains(named))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count == 3, "the card, Message and Add")
        let mine = ContactCard("Ada", relation: .you) {} onAction: { _ in }
        let own = AppliedAccessibilityReading.values(in: mine.frame(width: 320))
        #expect(own.filter { $0 == ButtonChromeLook.labelAccessibility }.count == 1)
    }

    @Test("Opening and each action are written at info, by kind, never the name or the line, then run the app's")
    func contactLogs() {
        let log = MoleculeLog()
        let events = ContactCardEvents(log: log.log)
        var opened = 0
        var actions: [ContactCard.Action] = []
        ContactCardLook.open(events: events) { opened += 1 }
        ContactCardLook.tap(.add, events: events) { actions.append($0) }
        ContactCardLook.tap(.message, events: events) { actions.append($0) }
        #expect(opened == 1)
        #expect(actions == [.add, .message])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "opened"),
            LogCoverageTests.Written(.info, "actionTapped kind=add"),
            LogCoverageTests.Written(.info, "actionTapped kind=message")
        ])
    }

    @Test(
        "The picture leads the name and its line: mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func contactRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let card = ContactCard(
            "Asha Rao",
            subtitle: MoleculeDirection.probe(MoleculeDirection.red),
            relation: .unknown
        ) {} onAction: { _ in }
        .frame(width: 320)
        try MoleculeDirection.expect(
            MoleculeDirection.red,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
    }

    @Test("A contact card's tokens set its picture's size and its space, over the theme's")
    func contactTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ContactCardTokens()
        #expect(standard.resolvedAvatarSize == .medium)
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        let custom = standard.overridden(by: ContactCardTokens(avatarSize: .large))
        #expect(custom.resolvedAvatarSize == .large)
        #expect(Theme.Components().names(differingFrom: Theme.Components(contactCard: custom)) == ["contactCard"])
    }
}
