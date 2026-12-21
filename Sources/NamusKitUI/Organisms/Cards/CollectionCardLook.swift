import NamusKitCore
import SwiftUI

/// Which of a collection card's covers show, what it says and reads as, and what its taps do.
///
/// Pure value code but ``open(events:onOpen:)`` and ``share(events:onShare:)``, which write to the log.
enum CollectionCardLook {
    /// What activating the card asks for, through VoiceOver, Voice Control or Full Keyboard Access.
    enum Action: Hashable, Sendable {
        /// Open the collection, as a tap on the card does.
        case open
    }

    /// The covers shown, the first four, in order, each known as an album's tile is (``MediaMosaicLook/Tile``): by its
    /// picture, and which time the picture comes; so a cover keeps its picture, loaded once, as the app's list of
    /// covers changes around it.
    static func shownCovers(_ covers: [ImageReference]) -> [MediaMosaicLook.Tile<ImageReference>] {
        Array(MediaMosaicLook.tiles(covers).joined())
    }

    /// What VoiceOver hears of the card: one button, read by its words, "Birthday ideas, 12 items, Shared", its
    /// covers and its symbol left out, since its name says what it is; Voice Control answers to its name. Activating
    /// it, as VoiceOver's double tap, Voice Control's "Tap" and Full Keyboard Access do, runs ``Action/open``: the
    /// card's own tap, so it's written alike.
    static func cardAccessibility(title: Text, count: Int, isShared: Bool) -> ViewAccessibility {
        let words = [title, Text(countWords(count)), Text(sharingWords(isShared: isShared))]
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(SpokenList.joined(words) ?? title)),
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Action.open),
            inputLabels: [.given(title)]
        )
    }

    /// The symbol before whether the collection is shared: people where it's shared, a lock where it's private.
    static func sharingSymbol(isShared: Bool) -> String {
        isShared ? "person.2.fill" : "lock.fill"
    }

    /// "12 items": how many things the collection holds; "0 items" for a count below none, which no collection holds.
    static func countWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) items",
            bundle: #bundle,
            comment: """
                Under the name of a collection of saved things, such as a wishlist or a shortlist: how many things it \
                holds. The one form is for a single item.
                """
        )
    }

    /// "Shared" or "Private": whether people other than its owner see the collection.
    static func sharingWords(isShared: Bool) -> LocalizedStringResource {
        isShared
            ? LocalizedStringResource(
                "Shared",
                bundle: #bundle,
                comment: """
                    Under the name of a collection of saved things, such as a wishlist: other people see it too.
                    """
            )
            : LocalizedStringResource(
                "Private",
                bundle: #bundle,
                comment: """
                    Under the name of a collection of saved things, such as a wishlist: only its owner sees it.
                    """
            )
    }

    /// "Share": the button on a collection's card that shares the collection.
    static var shareWords: LocalizedStringResource {
        LocalizedStringResource(
            "Share",
            bundle: #bundle,
            comment: """
                A verb: the name of the button on the card of a collection of saved things, such as a wishlist, that \
                shares the collection with other people.
                """
        )
    }

    /// "Share Birthday ideas": what VoiceOver reads for Share on the card of the collection `title` names, so each of
    /// the cards side by side says which collection it shares.
    static func shareName(_ title: Text) -> Text {
        Text(
            "Share \(title)",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the button on the card of a collection of saved things, such as a wishlist, \
                that shares the collection with other people: Share, a verb, then the collection's name, such as \
                Share Birthday ideas.
                """
        )
    }

    /// What a tap on the card does: writes it to `events`, then runs the app's `onOpen`.
    static func open(events: CollectionCardEvents, onOpen: () -> Void) {
        events.opened()
        onOpen()
    }

    /// What a tap on Share does: writes it to `events`, then runs the app's `onShare`.
    static func share(events: CollectionCardEvents, onShare: () -> Void) {
        events.shareTapped()
        onShare()
    }
}

/// What a collection's card writes to the log, under "ui.collection-card": a person opening it, and sharing it. Never
/// its name, its count or its covers.
struct CollectionCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.collection-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the collection.
    func opened() {
        log.info("opened")
    }

    /// A person tapped Share.
    func shareTapped() {
        log.info("shareTapped")
    }
}

/// A collection card's lengths where it's drawn: its tokens over the theme's, at the density there.
struct CollectionCardMetrics: Hashable {
    /// The space between the card's edge and its words.
    let padding: CGFloat
    /// The space between its covers.
    let coverSpacing: CGFloat

    /// The metrics of a card with `tokens` in `theme`.
    init(_ tokens: CollectionCardTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        coverSpacing = TokenSafety.spacing(tokens.coverSpacing, in: theme, standard: theme.spacing.xxSmall)
    }
}
