import NamusKitCore
import SwiftUI

/// A contact someone shared, as a message shows it: their picture, name and a line under it, such as a phone number,
/// with what people can do with it. A tap on the card opens the contact.
///
/// ```swift
/// SharedContactCard(shared.name, colorSeed: shared.id, subtitle: Text(shared.phone), relation: .unknown) {
///     open(shared)
/// } onAction: { action in
///     switch action {
///     case .message: startChat(with: shared)
///     case .add: addToContacts(shared)
///     }
/// }
/// ```
///
/// What it offers is the app's to say, with `actions`; left out, it follows who the contact is to the person: someone
/// in their contacts gets Message; someone who isn't gets Message and Add, to save them; and the person's own card
/// gets no actions. The person's own card says "You" under the name. The buttons sit side by side under a separator,
/// or one under the other at the accessibility text sizes, and the words wrap rather than being cut short. Inside the
/// kit's words, "Contact, Asha", the name is set apart from them where its direction differs, as Foundation's
/// localized formatting isolates an interpolated argument, so a name written right to left keeps the line in order.
///
/// - States: ``Relation/known``, ``Relation/unknown`` and ``Relation/you``; with or without a line under the name; the
///   app's own actions, or none.
/// - Interactions: a tap on the card runs `onOpen`; each action runs `onAction` with its ``Action``.
///
/// VoiceOver reads the card as a group named "Contact, Asha"; in it, the card's button by the name, then the line
/// under it, or "You", then each action as a button of its own, so a "Message" among several shared contacts is still
/// the one in its group. Voice Control answers to the name, and to each action's words. The card and each button show
/// the theme's focus ring and take taps over at least ``HitArea/minimumSize``. It writes to the log under
/// "ui.shared-contact-card", at info, a tap that opens the contact and each action, by its kind: never the name or the
/// line under it.
///
/// Don't use it for a person in a list: that's a row. Don't show a contact someone didn't choose to share.
///
/// - Made of: an ``Avatar``, the name and the line under it in text roles in a ``TextMarkStack``, a ``Separator``, and
///   the actions in ``TextButtonStyle``, from ``SharedContactCardTokens``.
/// - Used by: an app's message bubbles for a shared contact.
public struct SharedContactCard: View {
    /// Who the shared contact is to the person who sees the card.
    public enum Relation: Sendable, Hashable, CaseIterable {
        /// Someone in their contacts: the card offers Message, unless the app gives other actions.
        case known
        /// Someone who isn't in their contacts: the card offers Message and Add, unless the app gives other actions.
        case unknown
        /// The person themself: the card says "You" and offers nothing, unless the app gives actions.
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
    private let actions: [Action]
    private let onOpen: () -> Void
    private let onAction: (Action) -> Void

    /// Creates a shared contact's card.
    ///
    /// - Parameters:
    ///   - name: The contact's name, shown as it is.
    ///   - image: Their picture, as the app loaded it; nil, the default, shows initials.
    ///   - colorSeed: What picks their colour; pass a stable identifier when names can change. The name by default.
    ///   - subtitle: A line under the name, such as a phone number; none by default.
    ///   - relation: Who they are to the person, which says "You" on the person's own card, and decides the actions
    ///     offered when the app gives none; someone in their contacts by default.
    ///   - actions: The actions offered, in order, as the app's rules decide them, each once, where it first comes;
    ///     nil, the default, offers those of `relation`, and an empty list none.
    ///   - onOpen: What a tap on the card does: open the contact.
    ///   - onAction: What each action does, given which.
    public init(
        _ name: String,
        image: Image? = nil,
        colorSeed: String? = nil,
        subtitle: Text? = nil,
        relation: Relation = .known,
        actions: [Action]? = nil,
        onOpen: @escaping () -> Void,
        onAction: @escaping (Action) -> Void
    ) {
        self.name = name
        self.image = image
        self.colorSeed = colorSeed
        self.subtitle = subtitle
        self.relation = relation
        self.actions = (actions ?? SharedContactCardLook.actions(for: relation)).uniqued()
        self.onOpen = onOpen
        self.onAction = onAction
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let tokens = theme.components.sharedContactCard
        let events = SharedContactCardEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            Button {
                SharedContactCardLook.open(events: events, onOpen: onOpen)
            } label: {
                person(tokens: tokens)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(
                SharedContactCardLook.openAccessibility(name: name, subtitle: subtitle, relation: relation)
            )
            if !actions.isEmpty {
                let layout = theme.sideBySideLayout(spacing: theme.spacing.small, stackedSpacing: theme.spacing.xxSmall)
                Separator()
                layout {
                    ForEach(actions, id: \.self) { action in
                        Button {
                            SharedContactCardLook.tap(action, events: events, onAction: onAction)
                        } label: {
                            Text(SharedContactCardLook.title(of: action))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TextButtonStyle())
                    }
                }
                // Room for the marks Tamil and Telugu draw under the line, at the card's last edge.
                .textMarkRoom(.vertical)
            }
        }
        .viewAccessibility(SharedContactCardLook.accessibility(name: name))
        .holdsControls(!actions.isEmpty)
    }

    /// The picture, the name and the line under it.
    private func person(tokens: SharedContactCardTokens) -> some View {
        HStack(spacing: tokens.spacing(in: theme)) {
            Avatar(name, image: image, colorSeed: colorSeed, size: tokens.resolvedAvatarSize)
                .environment(\.avatarsNamedAround, true)
            TextMarkStack(spacing: theme.spacing.xxSmall) {
                Text(verbatim: name)
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    subtitle
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if relation == .you {
                    Text(SharedContactCardLook.you)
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

/// What a shared contact's card offers, what VoiceOver hears of it, and what its taps do: pure value code, which
/// writes only what its caller passes it.
enum SharedContactCardLook {
    /// The actions a card offers someone with `relation` to the person when the app gives none: Message for a
    /// contact, Message and Add for someone who isn't one, and none on the person's own card.
    static func actions(for relation: SharedContactCard.Relation) -> [SharedContactCard.Action] {
        switch relation {
        case .known: [.message]
        case .unknown: [.message, .add]
        case .you: []
        }
    }

    /// What VoiceOver hears of the whole card: a group named "Contact, Asha", whose button and actions keep their own
    /// words, so each action is heard in its contact's group.
    static func accessibility(name: String) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(contactWords(name))))
    }

    /// What VoiceOver hears of the card's button: the name, then the line under it, or "You" on the person's own card;
    /// and the name as people say it for Voice Control.
    static func openAccessibility(
        name: String,
        subtitle: Text?,
        relation: SharedContactCard.Relation
    ) -> ViewAccessibility {
        let you = relation == .you ? Text(Self.you) : nil
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(Text(verbatim: name))),
            value: SpokenList.joined([subtitle, you].compactMap(\.self)).map(ViewAccessibility.Words.given),
            inputLabels: [.given(Text(verbatim: name))]
        )
    }

    /// What a tap on the card does: writes it, then runs `onOpen`.
    static func open(events: SharedContactCardEvents, onOpen: () -> Void) {
        events.opened()
        onOpen()
    }

    /// What a tap on an action does: writes it, by its kind, then runs `onAction`.
    static func tap(
        _ action: SharedContactCard.Action,
        events: SharedContactCardEvents,
        onAction: (SharedContactCard.Action) -> Void
    ) {
        events.actionTapped(action)
        onAction(action)
    }

    /// The action's name, as the log writes it: "message" or "add".
    static func name(of action: SharedContactCard.Action) -> String {
        switch action {
        case .message: "message"
        case .add: "add"
        }
    }

    /// The action's button words.
    static func title(of action: SharedContactCard.Action) -> LocalizedStringResource {
        switch action {
        case .message:
            LocalizedStringResource(
                "shared-contact-card.message",
                defaultValue: "Message",
                bundle: #bundle,
                comment: """
                    A verb: the button under a contact someone shared in a conversation that starts a conversation \
                    with that contact.
                    """
            )
        case .add:
            LocalizedStringResource(
                "shared-contact-card.add",
                defaultValue: "Add",
                bundle: #bundle,
                comment: """
                    A verb: the button under a contact someone shared in a conversation that saves that contact to \
                    the person's own contacts.
                    """
            )
        }
    }

    /// "Contact, Asha": what VoiceOver calls a shared contact's card. Foundation's localized formatting sets the name
    /// apart from the words around it where its direction differs from theirs.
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

    /// "You": what a shared contact's card says under the name when the contact is the person who sees it, keyed, so
    /// another "You", such as a sender's, can take another translation.
    static var you: LocalizedStringResource {
        LocalizedStringResource(
            "shared-contact-card.you",
            defaultValue: "You",
            bundle: #bundle,
            comment: """
                Under the name on a contact someone shared in a conversation, when that contact is the person reading \
                it: it's their own contact card.
                """
        )
    }
}

/// What a shared contact's card writes to the log, under "ui.shared-contact-card": a tap that opens the contact, and
/// each action, by its kind. Never the name or the line under it.
struct SharedContactCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.shared-contact-card"

    /// Events written to `log`, under the shared contact card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the card, to open the contact.
    func opened() {
        log.info("opened")
    }

    /// A person tapped `action`.
    func actionTapped(_ action: SharedContactCard.Action) {
        log.info("actionTapped kind=\(public: SharedContactCardLook.name(of: action))")
    }
}

#Preview("Shared contact card") {
    ThemesPreview {
        SharedContactCard("Asha Rao", subtitle: Text(verbatim: SamplePhoneNumber.full), relation: .unknown) {
        } onAction: { _ in
        }
        .frame(width: 280)
        SharedContactCard("Ravi Kumar", relation: .known) {} onAction: { _ in }
            .frame(width: 280)
        SharedContactCard("Anya Lal", relation: .you) {} onAction: { _ in }
            .frame(width: 280)
        SharedContactCard("Sara Cohen", relation: .unknown, actions: [.add]) {} onAction: { _ in }
            .frame(width: 280)
    }
}
