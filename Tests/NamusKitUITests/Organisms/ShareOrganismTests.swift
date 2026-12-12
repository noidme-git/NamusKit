import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The place row and the shared contact's card.
@MainActor
struct ShareOrganismTests {
    static let cafe = Text(verbatim: "Corner Café")

    /// The café's row, with its address, distance and symbol.
    static func cafeRow(isChosen: Bool) -> PlaceRow {
        PlaceRow(
            cafe,
            address: Text(verbatim: "12 Market Road"),
            distance: Measurement(value: 240, unit: .meters),
            systemImage: "cup.and.saucer.fill",
            index: 0,
            isChosen: isChosen
        ) {}
    }

    // MARK: - Place row

    @Test("A place row is a button read by its words; Selected once chosen; Voice Control answers to the name alone")
    func placeWords() {
        let chosen = PlaceRowLook.accessibility(name: Self.cafe, isChosen: true)
        #expect(chosen.element == .asDrawn, "a button reads its label's words, name first")
        #expect(chosen.label == .own)
        #expect(chosen.traits.contains(.isSelected))
        #expect(chosen.inputLabels.map(\.spokenEnglish) == ["Corner Café"])
        #expect(PlaceRowLook.accessibility(name: Self.cafe, isChosen: false).traits.contains(.isSelected) == false)
        let applied = AppliedAccessibilityReading.values(in: Self.cafeRow(isChosen: true))
        #expect(applied.contains(chosen))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "the theme's focus ring, taps over the minimum")
        #expect(applied.contains(.hidden), "the place's symbol and the checkmark are left out")
    }

    @Test("A place may be named by a key, a resource, a string or a Text: Voice Control answers to the name in each")
    func placeNames() {
        let rows = [
            PlaceRow(LocalizedStringKey("Corner Café"), index: 0) {},
            PlaceRow(LocalizedStringResource("Corner Café"), index: 0) {},
            PlaceRow(String("Corner Café"), index: 0) {},
            PlaceRow(Self.cafe, index: 0) {}
        ]
        for (index, row) in rows.enumerated() {
            let applied = AppliedAccessibilityReading.values(in: row)
            let names = applied.flatMap { $0.inputLabels.map(\.spokenEnglish) }
            #expect(names == ["Corner Café"], "initialiser \(index)")
        }
    }

    @Test("The row fills the place's symbol, the kit's pin without one, and a location arrow for the person's own")
    func placeSymbols() {
        #expect(PlaceRowLook.symbol("cup.and.saucer.fill", isCurrentLocation: false) == "cup.and.saucer.fill")
        #expect(PlaceRowLook.symbol(nil, isCurrentLocation: false) == PlaceRowLook.pinSymbol)
        let here = PlaceRowLook.symbol("cup.and.saucer.fill", isCurrentLocation: true)
        #expect(here == PlaceRowLook.currentLocationSymbol)
    }

    @Test("A tap is written at info by the row's index, never the place, then chooses it")
    func placeChoose() {
        let log = ComponentLog()
        var chosen = 0
        PlaceRowLook.choose(index: 3, events: PlaceRowEvents(log: log.log)) { chosen += 1 }
        #expect(chosen == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen index=3")])
    }

    @Test(
        "The place's name follows its symbol and leads the row: mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func placeRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let row = PlaceRow(ComponentDirection.probe(ComponentDirection.red), index: 0, isChosen: true) {}
            .frame(width: 320)
        try ComponentDirection.expect(
            ComponentDirection.red,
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

    // MARK: - Shared contact card

    @Test("A contact offers Message; someone else Message and Add; the person's own card nothing")
    func contactActions() {
        #expect(SharedContactCardLook.actions(for: .known) == [.message])
        #expect(SharedContactCardLook.actions(for: .unknown) == [.message, .add])
        #expect(SharedContactCardLook.actions(for: .you).isEmpty)
        #expect(String(localized: SharedContactCardLook.title(of: .message)) == "Message")
        #expect(String(localized: SharedContactCardLook.title(of: .add)) == "Add")
        #expect(String(localized: SharedContactCardLook.you) == "You")
    }

    /// How many buttons `card` draws: the card's own, and one for each action it offers.
    static func buttons(_ card: SharedContactCard) -> Int {
        AppliedAccessibilityReading.values(in: card.frame(width: 320))
            .filter { $0 == ButtonChromeLook.labelAccessibility }
            .count
    }

    @Test("The app's own actions replace the relation's: Add alone, or none, even for someone who isn't a contact")
    func contactAppActions() {
        #expect(Self.buttons(SharedContactCard("Sara", relation: .unknown, actions: [.add]) {} onAction: { _ in }) == 2)
        #expect(Self.buttons(SharedContactCard("Sara", relation: .unknown, actions: []) {} onAction: { _ in }) == 1)
        #expect(Self.buttons(SharedContactCard("Ada", relation: .you, actions: [.message]) {} onAction: { _ in }) == 2)
    }

    @Test("An action the app gives twice is offered once, so no two buttons share an identity")
    func contactRepeatedActions() {
        let actions: [SharedContactCard.Action] = [.message, .add, .message]
        let card = SharedContactCard("Sara", relation: .unknown, actions: actions) {} onAction: { _ in }
        #expect(Self.buttons(card) == 3, "the card's own button, Message and Add")
    }

    @Test("The card is a group named Contact and the name; its button reads the name, with its line or You")
    func contactWords() {
        let group = SharedContactCardLook.accessibility(name: "Asha Rao")
        #expect(group.element == .container, "a Message among several contacts is heard in its contact's group")
        #expect(AccessibilityWords(group).label == "Contact, Asha Rao")
        let card = SharedContactCardLook.openAccessibility(
            name: "Asha Rao",
            subtitle: Text(verbatim: "+91 98765 43210"),
            relation: .unknown
        )
        let words = AccessibilityWords(card)
        #expect(card.element == .ignoringParts)
        #expect(words.label == "Asha Rao")
        #expect(words.value == "+91 98765 43210")
        #expect(words.inputLabels == ["Asha Rao"], "Voice Control matches the name as people say it")
        let mine = SharedContactCardLook.openAccessibility(name: "Ada", subtitle: nil, relation: .you)
        #expect(AccessibilityWords(mine).value == "You")
        let plain = SharedContactCardLook.openAccessibility(name: "Ravi", subtitle: nil, relation: .known)
        #expect(plain.value == nil)
    }

    /// A name written right to left inside "Contact, %@" could reverse the line around it without the isolates, which
    /// Foundation's localized formatting puts round an argument whose direction differs: once, so the kit adds none.
    @Test("A name in Hebrew or Arabic is set apart inside the kit's words, once, so they keep their order", arguments: [
        "שרה כהן", "سارة"
    ])
    func contactNameIsolated(name: String) {
        let words = String(localized: SharedContactCardLook.contactWords(name))
        #expect(words == "Contact, \u{2068}" + name + "\u{2069}")
    }

    @Test("Drawn, the card is its named group; the card and each action take the focus ring; the own card has one")
    func contactControls() {
        let unknown = SharedContactCard("Asha Rao", relation: .unknown) {} onAction: { _ in }
        let applied = AppliedAccessibilityReading.values(in: unknown.frame(width: 320))
        #expect(applied.contains(SharedContactCardLook.accessibility(name: "Asha Rao")))
        let named = SharedContactCardLook.openAccessibility(name: "Asha Rao", subtitle: nil, relation: .unknown)
        #expect(applied.contains(named))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count == 3, "the card, Message and Add")
        let mine = SharedContactCard("Ada", relation: .you) {} onAction: { _ in }
        let own = AppliedAccessibilityReading.values(in: mine.frame(width: 320))
        #expect(own.filter { $0 == ButtonChromeLook.labelAccessibility }.count == 1)
    }

    @Test("Opening and each action are written at info, by kind, never the name or the line, then run the app's")
    func contactLogs() {
        let log = ComponentLog()
        let events = SharedContactCardEvents(log: log.log)
        var opened = 0
        var actions: [SharedContactCard.Action] = []
        SharedContactCardLook.open(events: events) { opened += 1 }
        SharedContactCardLook.tap(.add, events: events) { actions.append($0) }
        SharedContactCardLook.tap(.message, events: events) { actions.append($0) }
        #expect(opened == 1)
        #expect(actions == [.add, .message])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "opened"),
            LogCoverageTests.Written(.info, "actionTapped kind=add"),
            LogCoverageTests.Written(.info, "actionTapped kind=message")
        ])
    }

    @Test(
        "In Hindi, Tamil or Telugu the kit's Message, Add and You draw inside a narrow phone, at the largest size too",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func contactScripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let card = SharedContactCard(sample.name, relation: .you, actions: [.message, .add]) {} onAction: { _ in }
        try ComponentScripts.expectInside(
            card,
            textSize: textSize,
            locale: Locale(identifier: sample.language),
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "The picture leads the name and its line: mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func contactRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let card = SharedContactCard(
            "Asha Rao",
            subtitle: ComponentDirection.probe(ComponentDirection.red),
            relation: .unknown
        ) {} onAction: { _ in }
        .frame(width: 320)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
    }

    @Test("A contact card's tokens set its picture's size and its space, over the theme's")
    func contactTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = SharedContactCardTokens()
        #expect(standard.resolvedAvatarSize == .medium)
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        let custom = standard.overridden(by: SharedContactCardTokens(avatarSize: .large))
        #expect(custom.resolvedAvatarSize == .large)
        let components = Theme.Components(sharedContactCard: custom)
        #expect(Theme.Components().names(differingFrom: components) == ["sharedContactCard"])
    }
}
