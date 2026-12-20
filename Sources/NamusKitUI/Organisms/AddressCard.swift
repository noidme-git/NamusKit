import Contacts
import NamusKitCore
import SwiftUI

/// A saved address on a card: what the person calls it, who receives deliveries there, its lines in the order its
/// country writes them, and a way to edit or delete it.
///
/// The card is drawn on the theme's ``SurfaceRole/card`` surface. Its name, such as "Home", and "Default" for the
/// address the person chose as their default, are ``Badge``s at its top; the recipient follows in the headline style,
/// then the street lines, area, city, region and postal code, laid out as the country of ``PostalAddress/countryCode``
/// writes an address, then the landmark and the phone number in the secondary style, the app's note, such as
/// "Delivers tomorrow", and last the person's ``PostalAddress/instructions`` for whoever delivers there, as a caption.
/// Empty parts are left out. Given `onEdit` or `onDelete`, a menu at the top trailing corner offers them, followed by
/// the app's own `menuItems`, such as "Set as default" or "Share". The space, the menu's inset and the badges' tone
/// come from ``AddressCardTokens``.
///
/// To let people choose one of their addresses, such as at checkout, make each card the content of a ``ChoiceGroup``
/// row. There the card draws only what it shows, and the group draws everything about choosing: the card, the
/// ``SelectionMark``, the tap, and why an address can't be chosen, such as "Doesn't deliver here". A card in a row
/// draws no menu and offers no actions of its own: give the row its Edit through the group's
/// ``ChoiceGroup/rowAccessory(_:)``, which sits outside the row's button.
///
/// ```swift
/// AddressCard(order.address)
/// AddressCard(address, onEdit: { editing = address }, onDelete: { remove(address) })
/// AddressCard(address, onEdit: edit, onDelete: delete, menuItems: [
///     MenuAction(id: "default", "Set as default", systemImage: "star") { makeDefault(address) }
/// ])
///
/// ChoiceGroup("Deliver to", options: addresses, selection: $addressID) { address in
///     AddressCard(address)
/// } disabledReason: { address in
///     delivers(to: address) ? nil : Text("Doesn't deliver here")
/// }
/// .rowAccessory { address in
///     IconButton("Edit", systemImage: "pencil") { editing = address }
/// }
/// ```
///
/// VoiceOver reads the card as one element: the address, its parts in the order shown, then "Default", the note and
/// the instructions. "Edit" and "Delete" are among its actions, then the app's items by their titles, so no one needs
/// the menu. Voice Control answers to the address's name,
/// or the recipient's where it has none. In a ``ChoiceGroup`` row, it's what the row's button reads, heard as selected
/// while it's chosen.
///
/// It writes to the log under "ui.address-card": at info when a person asks to edit or delete it, or chooses one of
/// the app's items, by its place in the menu. Never the address, its instructions, or an item's words or identifier.
/// The ``ChoiceGroup`` a card is chosen in writes the choice.
///
/// Don't use it for an address being typed: that's the app's address form. Don't use it to show a place on a map:
/// that's a place row.
///
/// - Made of: ``Badge``s, the address's parts in text roles, and an ``Icon`` that opens a `Menu` to edit or delete it
///   and to run the app's ``MenuAction``s, on the theme's card surface.
/// - Used by: an app's checkout, in a ``ChoiceGroup``, its saved addresses and its order details.
public struct AddressCard: View {
    private let address: PostalAddress
    /// The address's lines, worked out once from the address, a value, rather than on each drawing.
    private let parts: [AddressCardLook.Part]
    private let note: Text?
    private let onEdit: (() -> Void)?
    private let onDelete: (() -> Void)?
    private let menuItems: [MenuAction]

    /// Creates an address card.
    ///
    /// - Parameters:
    ///   - address: The address to show.
    ///   - note: A short note under it, such as "Delivers tomorrow"; none by default.
    ///   - onEdit: What editing it does; nil for no Edit. A card in a ``ChoiceGroup`` row offers none.
    ///   - onDelete: What deleting it does; nil for no Delete. A card in a ``ChoiceGroup`` row offers none.
    ///   - menuItems: The app's own items, after Edit and Delete, in the order given; none by default. A card in a
    ///     ``ChoiceGroup`` row offers none.
    public init(
        _ address: PostalAddress,
        note: Text? = nil,
        onEdit: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        menuItems: [MenuAction] = []
    ) {
        self.address = address
        parts = AddressCardLook.parts(of: address)
        self.note = note
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.menuItems = menuItems
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isChoiceRowContent) private var isRowContent
    @EnvironmentLog private var log

    /// The card, or, in a ``ChoiceGroup`` row, what it shows.
    public var body: some View {
        let tokens = theme.components.addressCard
        if isRowContent {
            content(tokens: tokens, reservesMenu: false)
                .viewAccessibility(AddressCardLook.accessibility(address, parts: parts, note: note, offers: []))
        } else {
            content(tokens: tokens, reservesMenu: hasMenu)
                .padding(TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium))
                .surface(.card)
                .overlay(alignment: .topTrailing) {
                    if hasMenu {
                        menu
                            .padding(TokenSafety.spacing(tokens.menuInset, in: theme, standard: theme.spacing.xSmall))
                    }
                }
                .viewAccessibility(
                    AddressCardLook.accessibility(
                        address,
                        parts: parts,
                        note: note,
                        offers: offers,
                        menuItems: menuItems
                    )
                ) { (action: AddressCardLook.Action) in
                    run(action)
                }
        }
    }

    /// The badges, lines, note and instructions, with room at the trailing edge for the menu where it
    /// `reservesMenu`.
    private func content(tokens: AddressCardTokens, reservesMenu: Bool) -> some View {
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xxSmall)
        return VStack(alignment: .leading, spacing: spacing) {
            badges(tone: tokens.badgeTone ?? .accent)
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                Text(verbatim: part.text)
                    .textRole(part.role)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note {
                note
                    .textLook(AddressCardLook.noteLook)
            }
            if !address.instructions.isEmpty {
                Text(verbatim: address.instructions)
                    .textLook(AddressCardLook.instructionsLook)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, reservesMenu ? HitArea.minimumSize : 0)
    }

    /// The address's name and "Default", where it has them.
    @ViewBuilder
    private func badges(tone: Tone) -> some View {
        if !address.label.isEmpty || address.isDefault {
            FlowStack(spacing: \.xxSmall) {
                if !address.label.isEmpty {
                    Badge(address.label, tone: tone)
                }
                if address.isDefault {
                    Badge(AddressCardLook.defaultWords, tone: tone)
                }
            }
        }
    }

    /// The menu that edits or deletes the address, then runs the app's items.
    private var menu: some View {
        Menu {
            if onEdit != nil {
                Button {
                    run(.edit)
                } label: {
                    Text(AddressCardLook.editWords)
                }
            }
            if onDelete != nil {
                Button(role: .destructive) {
                    run(.delete)
                } label: {
                    Text(KitWords.delete)
                }
            }
            ForEach(menuItems) { item in
                MenuActionButton(item: item) {
                    run(.menuItem(item.id))
                }
            }
        } label: {
            Icon(systemImage: AddressCardLook.menuSymbol)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.circle))
        .menuIndicator(.hidden)
    }

    /// What people can do to the card: edit it and delete it, where the app offers them.
    private var offers: Set<AddressCardLook.Action> {
        var offers: Set<AddressCardLook.Action> = []
        if onEdit != nil { offers.insert(.edit) }
        if onDelete != nil { offers.insert(.delete) }
        return offers
    }

    /// Whether the card has a menu: it offers Edit or Delete, or the app gave items of its own.
    private var hasMenu: Bool {
        !offers.isEmpty || !menuItems.isEmpty
    }

    /// Runs `action`, written to the log first; nothing for an action the card doesn't offer.
    private func run(_ action: AddressCardLook.Action) {
        let handler: (() -> Void)? = switch action {
        case .edit: onEdit
        case .delete: onDelete
        case .menuItem: nil
        }
        AddressCardLook.run(action, events: AddressCardEvents(log: log), menuItems: menuItems, handler: handler)
    }
}

/// What an address card shows, what VoiceOver hears of it, and what its actions do.
enum AddressCardLook {
    /// What people can do to an address card.
    enum Action: Hashable, Sendable {
        /// Edit it.
        case edit
        /// Delete it.
        case delete
        /// Run one of the app's items, the one with this identifier.
        case menuItem(MenuAction.ID)
    }

    /// One line of the address, and the text role it's drawn in.
    struct Part: Equatable {
        /// The line's words, as the person typed them.
        let text: String
        /// The role it's drawn in.
        let role: TextRole
    }

    /// The look of the note under an address: the footnote style, in the secondary colour.
    static var noteLook: TextLook {
        TextLook(.footnote, coloring: .secondary)
    }

    /// The look of the person's instructions, last on the card: a caption.
    static var instructionsLook: TextLook {
        TextLook(.caption)
    }

    /// The symbol of the menu that edits or deletes it.
    static let menuSymbol = "ellipsis.circle"

    /// The lines of `address`, in the order the card shows them: the recipient, the postal lines as its country writes
    /// them, the landmark and the phone number. Empty parts are left out.
    static func parts(of address: PostalAddress) -> [Part] {
        var parts: [Part] = []
        if !address.recipientName.isEmpty {
            parts.append(Part(text: address.recipientName, role: .headline))
        }
        parts += postalLines(of: address).map { Part(text: $0, role: .body) }
        for detail in [address.landmark, address.phoneNumber] where !detail.isEmpty {
            parts.append(Part(text: detail, role: .secondary))
        }
        return parts
    }

    /// The street lines, area, city, region and postal code of `address`, in the order and on the lines its country
    /// writes them, as the system's postal address formatter lays them out; empty lines left out.
    static func postalLines(of address: PostalAddress) -> [String] {
        let postal = CNMutablePostalAddress()
        postal.street = address.lines.filter { !$0.isEmpty }.joined(separator: "\n")
        postal.subLocality = address.locality
        postal.city = address.city
        postal.state = address.region
        postal.postalCode = address.postalCode
        postal.isoCountryCode = address.countryCode
        return CNPostalAddressFormatter.string(from: postal, style: .mailingAddress)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// What VoiceOver hears of a card: one element read by the address's name and `parts`, its lines as ``parts(of:)``
    /// gives them, with "Default", the note and the person's instructions as its value, the instructions last, and
    /// "Edit" and "Delete" among its actions where it `offers` them, then the app's `menuItems` by their titles. Voice
    /// Control answers to the address's name, or the recipient's. In a ``ChoiceGroup`` row it offers nothing: the row
    /// is the button, and its accessory the Edit.
    @MainActor
    static func accessibility(
        _ address: PostalAddress,
        parts: [Part],
        note: Text?,
        offers: Set<Action>,
        menuItems: [MenuAction] = []
    ) -> ViewAccessibility {
        let name = [address.label].filter { !$0.isEmpty }.map { Text(verbatim: $0) }
        let label = SpokenList.joined(name + parts.map { Text(verbatim: $0.text) })
        let states: [Text] = address.isDefault ? [Text(defaultWords)] : []
        let instructions = [address.instructions].filter { !$0.isEmpty }.map { Text(verbatim: $0) }
        let value = SpokenList.joined(states + (note.map { [$0] } ?? []) + instructions)
        let spokenName = [address.label, address.recipientName].first { !$0.isEmpty }
        var actions: [ViewAccessibility.NamedAction] = []
        if offers.contains(.edit) {
            actions.append(ViewAccessibility.NamedAction(.kit(editWords), runs: Action.edit))
        }
        if offers.contains(.delete) {
            actions.append(ViewAccessibility.NamedAction(.kit(KitWords.delete), runs: Action.delete))
        }
        for item in menuItems {
            actions.append(ViewAccessibility.NamedAction(.given(item.title), runs: Action.menuItem(item.id)))
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: label.map { .words(.given($0)) } ?? .own,
            value: value.map(ViewAccessibility.Words.given),
            actions: actions,
            inputLabels: spokenName.map { [.given(Text(verbatim: $0))] } ?? []
        )
    }

    /// Writes `action` to `events`, then runs what it does: `handler` for Edit and Delete, nothing where the card
    /// doesn't offer it (`handler` is nil); for one of the app's items, the item of `menuItems` with its identifier,
    /// written by its place in the menu, and nothing where the menu no longer holds it, so a menu whose items changed
    /// never runs one in place of another.
    @MainActor
    static func run(
        _ action: Action,
        events: AddressCardEvents,
        menuItems: [MenuAction] = [],
        handler: (() -> Void)? = nil
    ) {
        switch action {
        case .edit, .delete:
            guard let handler else { return }
            if action == .edit {
                events.editTapped()
            } else {
                events.deleteTapped()
            }
            handler()
        case .menuItem(let id):
            guard let index = menuItems.firstIndex(where: { $0.id == id }) else { return }
            events.menuItemChosen(index: index)
            menuItems[index].perform()
        }
    }

    /// "Default": the badge on the address the person chose to use unless they pick another.
    static var defaultWords: LocalizedStringResource {
        LocalizedStringResource(
            "Default",
            bundle: #bundle,
            comment: "A small label on a saved address: the one used unless the person picks another."
        )
    }

    /// "Edit": the action that edits the address.
    static var editWords: LocalizedStringResource {
        LocalizedStringResource(
            "Edit",
            bundle: #bundle,
            comment: "The menu item and action on a saved address that opens it to change it."
        )
    }
}

#Preview("Address card") {
    @Previewable @State var chosen: String? = "home"
    let home = PostalAddress(
        id: "home", label: "Home", recipientName: "Ada Lovelace", phoneNumber: "+91 90000 00000",
        lines: ["Flat 4B", "2nd Cross Road"], landmark: "Near the post office", city: "Bengaluru",
        region: "Karnataka", postalCode: "560001", countryCode: "IN", isDefault: true
    )
    let work = PostalAddress(id: "work", label: "Work", lines: ["12 Park Street"], city: "Kolkata", countryCode: "IN")
    ThemesPreview {
        AddressCard(home, note: Text(verbatim: "Delivers tomorrow"), onEdit: {}, onDelete: {})
        AddressCard(
            PostalAddress(id: "gate", label: "Home", city: "Bengaluru", instructions: "Leave it with the guard"),
            onEdit: {},
            menuItems: [MenuAction(id: "share", String("Share"), systemImage: "square.and.arrow.up") {}]
        )
        ChoiceGroup(String("Deliver to"), options: [home, work], selection: $chosen) { address in
            AddressCard(address)
        } disabledReason: { address in
            address.id == "work" ? Text(verbatim: "Doesn't deliver here") : nil
        }
        .rowAccessory { _ in
            IconButton(String("Edit"), systemImage: "pencil") {}
        }
    }
    .frame(width: 320)
}
