import NamusKitCore
import SwiftUI

/// A contact someone shared, as a message shows it: their picture, name and a line under it, such as a phone number,
/// with what people can do with it. A tap on the card opens the contact.
///
/// ```swift
/// ContactCard(shared.name, colorSeed: shared.id, subtitle: Text(shared.phone), relation: .unknown) {
///     open(shared)
/// } onAction: { action in
///     switch action {
///     case .message: startChat(with: shared)
///     case .add: addToContacts(shared)
///     }
/// }
/// ```
///
/// What it offers follows who the contact is to the person: someone in their contacts gets Message; someone who
/// isn't gets Message and Add, to save them; and the person's own card gets no actions, and says "You" under the
/// name. The buttons sit side by side under a separator, or one under the other at the accessibility text sizes, and
/// the words wrap rather than being cut short.
///
/// - States: ``Relation/known``, ``Relation/unknown`` and ``Relation/you``; with or without a line under the name.
/// - Interactions: a tap on the card runs `onOpen`; Message and Add run `onAction` with their ``Action``.
///
/// VoiceOver reads the card as a button, "Contact, Asha", then the line under the name, or "You", then each action as
/// a button of its own. Voice Control answers to the name, and to each action's words. The card and each button show
/// the theme's focus ring and take taps over at least ``HitArea/minimumSize``. It writes to the log under
/// "ui.contact-card", at info, a tap that opens the contact and each action, by its kind: never the name or the line
/// under it.
///
/// Don't use it for a person in a list: that's a row. Don't show a contact someone didn't choose to share.
///
/// - Made of: an ``Avatar``, the name and the line under it in text roles, a ``Separator``, and the actions in
///   ``TextButtonStyle``, from ``ContactCardTokens``.
/// - Used by: an app's message bubbles for a shared contact.
public struct ContactCard: View {
    /// Who the shared contact is to the person who sees the card.
    public enum Relation: Sendable, Hashable, CaseIterable {
        /// Someone in their contacts: the card offers Message.
        case known
        /// Someone who isn't in their contacts: the card offers Message and Add.
        case unknown
        /// The person themself: the card says "You" and offers nothing.
        case you
    }

    /// What people can do with a shared contact.
    public enum Action: Sendable, Hashable, CaseIterable {
        /// Start a conversation with them.
        case message
        /// Save them to the person's contacts.
        case add
    }

    private let name: String
    private let image: Image?
    private let colorSeed: String?
    private let subtitle: Text?
    private let relation: Relation
    private let onOpen: () -> Void
    private let onAction: (Action) -> Void

    /// Creates a contact card.
    ///
    /// - Parameters:
    ///   - name: The contact's name, shown as it is.
    ///   - image: Their picture, as the app loaded it; nil, the default, shows initials.
    ///   - colorSeed: What picks their colour; pass a stable identifier when names can change. The name by default.
    ///   - subtitle: A line under the name, such as a phone number; none by default.
    ///   - relation: Who they are to the person, which decides the actions offered; someone in their contacts by
    ///     default.
    ///   - onOpen: What a tap on the card does: open the contact.
    ///   - onAction: What Message and Add do, given which.
    public init(
        _ name: String,
        image: Image? = nil,
        colorSeed: String? = nil,
        subtitle: Text? = nil,
        relation: Relation = .known,
        onOpen: @escaping () -> Void,
        onAction: @escaping (Action) -> Void
    ) {
        self.name = name
        self.image = image
        self.colorSeed = colorSeed
        self.subtitle = subtitle
        self.relation = relation
        self.onOpen = onOpen
        self.onAction = onAction
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let tokens = theme.components.contactCard
        let events = ContactCardEvents(log: log)
        let actions = ContactCardLook.actions(for: relation)
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            Button {
                ContactCardLook.open(events: events, onOpen: onOpen)
            } label: {
                person(tokens: tokens)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(ContactCardLook.openAccessibility(name: name, subtitle: subtitle, relation: relation))
            if !actions.isEmpty {
                let layout = theme.sideBySideLayout(spacing: theme.spacing.small, stackedSpacing: theme.spacing.xxSmall)
                Separator()
                layout {
                    ForEach(actions, id: \.self) { action in
                        Button {
                            ContactCardLook.tap(action, events: events, onAction: onAction)
                        } label: {
                            Text(ContactCardLook.title(of: action))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TextButtonStyle())
                    }
                }
            }
        }
    }

    /// The picture, the name and the line under it.
    private func person(tokens: ContactCardTokens) -> some View {
        HStack(spacing: tokens.spacing(in: theme)) {
            Avatar(name, image: image, colorSeed: colorSeed, size: tokens.resolvedAvatarSize)
                .environment(\.avatarsNamedAround, true)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                Text(verbatim: name)
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    subtitle
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if relation == .you {
                    Text(ContactCardLook.you)
                        .textRole(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom(.vertical)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }
}

/// What a contact card offers, what VoiceOver hears of it, and what its taps do: pure value code, which writes only
/// what its caller passes it.
enum ContactCardLook {
    /// The actions a card offers someone with `relation` to the person: Message for a contact, Message and Add for
    /// someone who isn't one, and none on the person's own card.
    static func actions(for relation: ContactCard.Relation) -> [ContactCard.Action] {
        switch relation {
        case .known: [.message]
        case .unknown: [.message, .add]
        case .you: []
        }
    }

    /// What VoiceOver hears of the card's button: "Contact, Asha", then the line under the name, or "You" on the
    /// person's own card; and the name alone for Voice Control.
    static func openAccessibility(name: String, subtitle: Text?, relation: ContactCard.Relation) -> ViewAccessibility {
        let you = relation == .you ? Text(Self.you) : nil
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(contactWords(name))),
            value: SpokenList.joined([subtitle, you].compactMap(\.self)).map(ViewAccessibility.Words.given),
            inputLabels: [.given(Text(verbatim: name))]
        )
    }

    /// What a tap on the card does: writes it, then runs `onOpen`.
    static func open(events: ContactCardEvents, onOpen: () -> Void) {
        events.opened()
        onOpen()
    }

    /// What a tap on an action does: writes it, by its kind, then runs `onAction`.
    static func tap(_ action: ContactCard.Action, events: ContactCardEvents, onAction: (ContactCard.Action) -> Void) {
        events.actionTapped(action)
        onAction(action)
    }

    /// The action's name, as the log writes it: "message" or "add".
    static func name(of action: ContactCard.Action) -> String {
        switch action {
        case .message: "message"
        case .add: "add"
        }
    }

    /// The action's button words.
    static func title(of action: ContactCard.Action) -> LocalizedStringResource {
        switch action {
        case .message:
            LocalizedStringResource(
                "contact-card.message",
                defaultValue: "Message",
                bundle: #bundle,
                comment: """
                    A verb: the button under a contact someone shared in a conversation that starts a conversation \
                    with that contact.
                    """
            )
        case .add:
            LocalizedStringResource(
                "contact-card.add",
                defaultValue: "Add",
                bundle: #bundle,
                comment: """
                    A verb: the button under a contact someone shared in a conversation that saves that contact to \
                    the person's own contacts.
                    """
            )
        }
    }

    /// "Contact, Asha": what VoiceOver reads of a shared contact's card, with the contact's name.
    static func contactWords(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Contact, \(name)",
            bundle: #bundle,
            comment: """
                What VoiceOver reads of a contact someone shared in a conversation: the word for a contact card, then \
                the contact's name, such as Contact, Asha.
                """
        )
    }

    /// "You": what a shared contact's card says under the name when the contact is the person who sees it.
    static var you: LocalizedStringResource {
        LocalizedStringResource(
            "You",
            bundle: #bundle,
            comment: """
                Under the name on a contact someone shared in a conversation, when that contact is the person reading \
                it: it's their own contact card.
                """
        )
    }
}

/// What a contact card writes to the log, under "ui.contact-card": a tap that opens the contact, and each action, by
/// its kind. Never the name or the line under it.
struct ContactCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.contact-card"

    /// Events written to `log`, under the contact card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the card, to open the contact.
    func opened() {
        log.info("opened")
    }

    /// A person tapped `action`.
    func actionTapped(_ action: ContactCard.Action) {
        log.info("actionTapped kind=\(public: ContactCardLook.name(of: action))")
    }
}

#Preview("Contact card") {
    ThemesPreview {
        ContactCard("Asha Rao", subtitle: Text(verbatim: "+91 98765 43210"), relation: .unknown) {} onAction: { _ in }
            .frame(width: 280)
        ContactCard("Ravi Kumar", relation: .known) {} onAction: { _ in }
            .frame(width: 280)
        ContactCard("Ada Lovelace", relation: .you) {} onAction: { _ in }
            .frame(width: 280)
    }
}
