import NamusKitCore
import SwiftUI

/// Where a collection card's covers go, what it says and reads as, and what its taps do.
///
/// Pure value code but ``open(events:onOpen:)`` and ``share(events:onShare:)``, which write to the log.
enum CollectionCardLook {
    /// The positions of the covers shown, row by row, as an album's tiles sit (``MediaMosaicLook/rows(count:)``):
    /// one alone, two side by side, three one over two, and four at most, two by two.
    static func coverRows(count: Int) -> [[Int]] {
        MediaMosaicLook.rows(count: min(count, MediaMosaicLook.shownMost))
    }

    /// What VoiceOver hears of the card beyond its button and its words: nothing more, since its words say what it is.
    static let cardAccessibility = ViewAccessibility(element: .combined)

    /// The symbol before whether the collection is shared: people where it's shared, a lock where it's private.
    static func sharingSymbol(isShared: Bool) -> String {
        isShared ? "person.2.fill" : "lock.fill"
    }

    /// "12 items": how many things the collection holds.
    static func countWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) items",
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
