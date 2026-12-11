import Contacts
import NamusKitCore
import SwiftUI

/// A saved address on a card: what the person calls it, who receives deliveries there, its lines in the order its
/// country writes them, and a way to edit or delete it.
///
/// The card is drawn on the theme's ``SurfaceRole/card`` surface. Its name, such as "Home", and "Default" for the
/// address the person chose as their default, are ``Badge``s at its top; the recipient follows in the headline style,
/// then the street lines, area, city, region and postal code, laid out as the country of ``PostalAddress/countryCode``
/// writes an address, then the landmark and the phone number in the secondary style. Empty parts are left out. Given
/// `onSelect`, the whole card is a button with a ``SelectionMark`` at its leading edge, as one choice among the
/// person's addresses at checkout; selected, the mark fills and the card is edged where the theme outlines selection.
/// An address that can't be used here, such as one the shop doesn't deliver to, can't be chosen, and its note, such as
/// "Doesn't deliver here", is in the warning tone. Given `onEdit` or `onDelete`, a menu at the top trailing corner
/// offers them. The space, the menu's inset, the badges' tone and the note's tone come from ``AddressCardTokens``.
///
/// ```swift
/// ForEach(addresses) { address in
///     AddressCard(
///         address,
///         isSelected: address.id == chosen,
///         note: deliverable(address) ? nil : Text("Doesn't deliver here"),
///         isAvailable: deliverable(address),
///         onSelect: { chosen = address.id },
///         onEdit: { editing = address },
///         onDelete: { remove(address) }
///     )
/// }
/// ```
///
/// VoiceOver reads the card as one element: the address, its parts in the order shown, then "Default" and the note;
/// a card people choose is a button, heard as selected while it is, and one that can't be used here is heard as
/// "Unavailable", as it's dimmed. "Edit" and "Delete" are among its actions, so no one needs the menu. Voice Control
/// answers to the address's name, or the recipient's where it has none. A card people don't choose is never drawn or
/// heard as selected, whatever `isSelected` says.
///
/// It writes to the log under "ui.address-card": at info when a person chooses it, with its identifier redacted, and
/// when they ask to edit or delete it. Never the address.
///
/// Don't use it for an address being typed: that's the app's address form. Don't use it to show a place on a map:
/// that's a place row.
///
/// - Made of: ``Badge``s, the address's parts in text roles, a ``SelectionMark`` when it's chosen among others, and an
///   ``Icon`` that opens a `Menu` to edit or delete it, on the theme's card surface.
/// - Used by: an app's checkout, saved addresses and order details.
public struct AddressCard: View {
    private let address: PostalAddress
    /// The address's lines, worked out once from the address, a value, rather than on each drawing.
    private let parts: [AddressCardLook.Part]
    private let choice: AddressCardLook.Choice
    private let note: Text?
    private let isAvailable: Bool
    private let onSelect: (() -> Void)?
    private let onEdit: (() -> Void)?
    private let onDelete: (() -> Void)?

    /// Creates an address card.
    ///
    /// - Parameters:
    ///   - address: The address to show.
    ///   - isSelected: Whether it's the address chosen among others; false by default. Only a card people choose,
    ///     given `onSelect`, is drawn and heard as selected.
    ///   - note: A short note under it, such as why it can't be used here; none by default.
    ///   - isAvailable: Whether it can be used here; false keeps it from being chosen and draws its note in the
    ///     warning tone. True by default.
    ///   - onSelect: What choosing it does; nil for a card people don't choose.
    ///   - onEdit: What editing it does; nil for no Edit.
    ///   - onDelete: What deleting it does; nil for no Delete.
    public init(
        _ address: PostalAddress,
        isSelected: Bool = false,
        note: Text? = nil,
        isAvailable: Bool = true,
        onSelect: (() -> Void)? = nil,
        onEdit: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) {
        self.address = address
        parts = AddressCardLook.parts(of: address)
        choice = AddressCardLook.Choice(isSelectable: onSelect != nil, isAvailable: isAvailable, isSelected: isSelected)
        self.note = note
        self.isAvailable = isAvailable
        self.onSelect = onSelect
        self.onEdit = onEdit
        self.onDelete = onDelete
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let tokens = theme.components.addressCard
        card(tokens: tokens)
            .overlay(alignment: .topTrailing) {
                if onEdit != nil || onDelete != nil {
                    menu
                        .padding(TokenSafety.spacing(tokens.menuInset, in: theme, standard: theme.spacing.xSmall))
                }
            }
            .viewAccessibility(
                AddressCardLook.accessibility(address, parts: parts, note: note, choice: choice, offers: offers)
            ) { (action: AddressCardLook.Action) in
                run(action)
            }
    }

    /// The card's surface and content: a button on the card surface when people choose it, else the card surface.
    @ViewBuilder
    private func card(tokens: AddressCardTokens) -> some View {
        if onSelect != nil {
            Button {
                run(.select)
            } label: {
                content(tokens: tokens)
            }
            .buttonStyle(.cardSurface(isSelected: choice.isSelected))
            .disabled(!isAvailable)
        } else {
            content(tokens: tokens)
                .surface(.card)
        }
    }

    /// The selection mark, badges, lines and note, padded, with room at the trailing edge for the menu.
    private func content(tokens: AddressCardTokens) -> some View {
        let padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xxSmall)
        return HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
            if onSelect != nil {
                SelectionMark(isSelected: choice.isSelected)
            }
            VStack(alignment: .leading, spacing: spacing) {
                badges(tone: tokens.badgeTone ?? .accent)
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Text(verbatim: part.text)
                        .textRole(part.role)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note {
                    HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                        if !isAvailable {
                            Icon(systemImage: AddressCardLook.unavailableSymbol)
                        }
                        note
                    }
                    .textLook(AddressCardLook.noteLook(isAvailable: isAvailable, tokens: tokens))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, onEdit != nil || onDelete != nil ? HitArea.minimumSize : 0)
        }
        .padding(padding)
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

    /// The menu that edits or deletes the address.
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
                    Text(AddressCardLook.deleteWords)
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

    /// What people can do to the card besides choosing it, which its ``AddressCardLook/Choice`` says: edit it and
    /// delete it, where the app offers them.
    private var offers: Set<AddressCardLook.Action> {
        var offers: Set<AddressCardLook.Action> = []
        if onEdit != nil { offers.insert(.edit) }
        if onDelete != nil { offers.insert(.delete) }
        return offers
    }

    /// Runs `action`, written to the log first; nothing for an action the card doesn't offer.
    private func run(_ action: AddressCardLook.Action) {
        let handler = switch action {
        case .select: isAvailable ? onSelect : nil
        case .edit: onEdit
        case .delete: onDelete
        }
        AddressCardLook.run(action, id: address.id, events: AddressCardEvents(log: log), handler: handler)
    }
}

/// What an address card shows, what VoiceOver hears of it, and what its actions do.
enum AddressCardLook {
    /// What people can do to an address card.
    enum Action: Hashable, Sendable {
        /// Choose it among the person's addresses.
        case select
        /// Edit it.
        case edit
        /// Delete it.
        case delete
    }

    /// One line of the address, and the text role it's drawn in.
    struct Part: Equatable {
        /// The line's words, as the person typed them.
        let text: String
        /// The role it's drawn in.
        let role: TextRole
    }

    /// The look of the note under an address: the footnote style, in the tokens' note tone, the warning by default,
    /// where it can't be used here, else in the secondary colour.
    static func noteLook(isAvailable: Bool, tokens: AddressCardTokens) -> TextLook {
        TextLook(.footnote, coloring: isAvailable ? .secondary : .tone(tokens.noteTone ?? .warning))
    }

    /// The symbol of the menu that edits or deletes it.
    static let menuSymbol = "ellipsis.circle"
    /// The symbol before the note of an address that can't be used here.
    static let unavailableSymbol = "exclamationmark.triangle.fill"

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
    /// gives them, with "Default", "Unavailable" where it's a `choice` that can't be used here, and the note as its
    /// value; a button where people can choose it now, heard as selected where its `choice` is; "Edit" and "Delete"
    /// among its actions where it `offers` them. Voice Control answers to the address's name, or the recipient's.
    @MainActor
    static func accessibility(
        _ address: PostalAddress,
        parts: [Part],
        note: Text?,
        choice: Choice,
        offers: Set<Action>
    ) -> ViewAccessibility {
        let name = [address.label].filter { !$0.isEmpty }.map { Text(verbatim: $0) }
        let label = SpokenList.joined(name + parts.map { Text(verbatim: $0.text) })
        var states: [Text] = address.isDefault ? [Text(defaultWords)] : []
        if case .unavailable = choice {
            states.append(Text(UnavailableWords.resource))
        }
        let value = SpokenList.joined(states + (note.map { [$0] } ?? []))
        let spokenName = [address.label, address.recipientName].first { !$0.isEmpty }
        let isSelectable = if case .available = choice { true } else { false }
        var traits: AccessibilityTraits = isSelectable ? .isButton : []
        if choice.isSelected {
            traits.formUnion(.isSelected)
        }
        var actions: [ViewAccessibility.NamedAction] = []
        if offers.contains(.edit) {
            actions.append(ViewAccessibility.NamedAction(.kit(editWords), runs: Action.edit))
        }
        if offers.contains(.delete) {
            actions.append(ViewAccessibility.NamedAction(.kit(deleteWords), runs: Action.delete))
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: label.map { .words(.given($0)) } ?? .own,
            value: value.map(ViewAccessibility.Words.given),
            traits: traits,
            activation: isSelectable ? ViewAccessibility.ActionValue(Action.select) : nil,
            actions: actions,
            inputLabels: spokenName.map { [.given(Text(verbatim: $0))] } ?? []
        )
    }

    /// Writes `action` to `events`, with the address's identifier redacted, then runs `handler`, what it does; nothing
    /// where the card doesn't offer it (`handler` is nil).
    static func run(_ action: Action, id: String, events: AddressCardEvents, handler: (() -> Void)?) {
        guard let handler else { return }
        switch action {
        case .select: events.selected(id: id)
        case .edit: events.editTapped()
        case .delete: events.deleteTapped()
        }
        handler()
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

    /// "Delete": the action that deletes the address.
    static var deleteWords: LocalizedStringResource {
        LocalizedStringResource(
            "Delete",
            bundle: #bundle,
            comment: "The menu item and action on a saved address that removes it."
        )
    }
}

#Preview("Address card") {
    ThemesPreview {
        AddressCard(
            PostalAddress(
                id: "home", label: "Home", recipientName: "Ada Lovelace", phoneNumber: "+91 90000 00000",
                lines: ["Flat 4B", "2nd Cross Road"], landmark: "Near the post office", city: "Bengaluru",
                region: "Karnataka", postalCode: "560001", countryCode: "IN", isDefault: true
            ),
            isSelected: true, onSelect: {}, onEdit: {}, onDelete: {}
        )
        AddressCard(
            PostalAddress(id: "work", label: "Work", lines: ["12 Park Street"], city: "Kolkata", countryCode: "IN"),
            note: Text(verbatim: "Doesn't deliver here"), isAvailable: false, onSelect: {}
        )
    }
    .frame(width: 320)
}
