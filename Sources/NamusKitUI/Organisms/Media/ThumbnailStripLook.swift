import NamusKitCore
import SwiftUI

/// How big a strip's pictures and play marks are, which picture it keeps in view, what each picture reads as, how many
/// items its heading counts, and what its taps do: pure value code, and the seam its views go through. One look for
/// every strip of pictures, ``ThumbnailStrip``'s and the row under a gallery's pages or a review.
enum ThumbnailStripLook {
    /// What VoiceOver asks of a picture: its activation opens it; "Try Again" loads a picture that failed to load.
    enum Action: Hashable, Sendable {
        case open
        case retry
    }

    /// The side of a strip's pictures, from a component's `token`: the token, or the theme's large control's side,
    /// and never under ``HitArea/minimumSize``, so the picture drawn is the area it takes taps over. The one rule for
    /// every strip, whichever component's tokens size it.
    static func side(_ token: CGFloat?, in theme: ResolvedTheme) -> CGFloat {
        max(TokenSafety.spacing(token, in: theme, standard: theme.sizes.controlSide(.large)), HitArea.minimumSize)
    }

    /// The side of a video's play mark: the caption's size at the default text size, which every strip's picture
    /// holds, since none is under the minimum tap area. It doesn't follow the text size, as the picture doesn't.
    static let playMarkSide = Typography.pointSize(of: .caption)

    /// The identifier of the picture showing, which the strip keeps in view; nil where none is, or where `selection`
    /// is outside `items`.
    static func shownID(_ selection: Int?, in items: [GalleryItem]) -> String? {
        guard let selection, items.indices.contains(selection) else { return nil }
        return items[selection].id
    }

    /// What VoiceOver hears of the picture `reading` reads, at `index` of `count`: one button, read as a photo or a
    /// video reads anywhere in the kit, then its place among the pictures, and selected while it's the one showing;
    /// with "Try Again" among its actions once its load failed.
    static func accessibility(
        _ reading: GalleryItemReading,
        at index: Int,
        of count: Int,
        isSelected: Bool
    ) -> ViewAccessibility {
        let place = Text(PositionWords.ofTotal(index + 1, count))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(reading.label),
            value: SpokenList.joined(reading.words + [place]).map { .given($0) },
            traits: isSelected ? [.isButton, .isSelected] : .isButton,
            activation: ViewAccessibility.ActionValue(Action.open),
            actions: reading.actions(retry: Action.retry)
        )
    }

    /// "See all": the action beside a strip's heading that opens every item on a screen of their own.
    static var seeAllWords: LocalizedStringResource {
        LocalizedStringResource(
            "See all",
            bundle: #bundle,
            comment: """
                The button beside the heading of a row of photos and videos, such as a conversation's "Media, links \
                and docs" or a profile's photos, that opens all of them on a screen of their own.
                """
        )
    }

    /// How many items a strip's heading counts: the app's `count` of all there are, which may be more than the strip
    /// shows, such as 24 where it shows the latest ten, and never fewer than the `shown` items; the shown items where
    /// the app gives no count.
    static func count(_ count: Int?, shown: Int) -> Int {
        max(count ?? shown, shown)
    }

    /// What a tap on the picture at `index` of `items` does: writes its place, then runs the app's `onOpen` with its
    /// identifier. Nothing where `index` is outside `items`.
    static func open(
        _ index: Int,
        in items: [GalleryItem],
        events: ThumbnailStripEvents,
        onOpen: (GalleryItem.ID) -> Void
    ) {
        guard items.indices.contains(index) else { return }
        events.thumbnailTapped(index: index)
        onOpen(items[index].id)
    }

    /// What a tap on See all does: writes it, then runs the app's `onSeeAll`.
    static func seeAll(events: ThumbnailStripEvents, onSeeAll: () -> Void) {
        events.seeAllTapped()
        onSeeAll()
    }

    /// How many items the strip's last picture counts, the items past the `shown` ones of the app's `count`, such as
    /// 21 where it shows 3 of 24; nil where it shows them all, the app gives no count, or there's no picture to cover.
    static func more(count: Int?, shown: Int) -> Int? {
        let more = Self.count(count, shown: shown) - shown
        return shown > 0 && more > 0 ? more : nil
    }

    /// How many pictures a row of `count` reads each of its pictures among: all of them, or, where the last is under
    /// the count of the rest (`hasMore`), the ones before it, which alone open as pictures.
    static func pictureCount(_ count: Int, hasMore: Bool) -> Int {
        hasMore ? max(count - 1, 0) : count
    }

    /// The count over a strip's last picture: a headline's size at the default text size, in even digits, in the
    /// colour of the surface under it. It doesn't follow the text size, as the picture under it doesn't.
    static let moreText = TextLook(
        .headline,
        pointSize: Typography.pointSize(of: .headline),
        usesMonospacedDigits: true,
        coloring: .inherited
    )

    /// What VoiceOver hears of the last picture under the count of the rest: one button, "21 more", which opens them
    /// all; the picture under the count isn't read, as it isn't opened.
    static func moreAccessibility(_ count: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(KitWords.more(count))),
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Action.open)
        )
    }

    /// What a tap on the count over the last picture does: writes it, then runs the app's `onSeeAll`.
    static func openMore(events: ThumbnailStripEvents, onSeeAll: () -> Void) {
        events.overflowTapped()
        onSeeAll()
    }
}

/// What a strip of pictures under a heading writes to the log, under "ui.thumbnail-strip": each picture opened, by its
/// place, and each See all, from the heading or from the count over the last picture. Never a title, an item's
/// identifier or what a picture shows; its heading writes its own action, and each picture its loads and retries.
struct ThumbnailStripEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.thumbnail-strip"

    /// Events written to `log`, under the strip's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the picture at `index` among those the strip shows.
    func thumbnailTapped(index: Int) {
        log.info("thumbnailTapped index=\(index)")
    }

    /// A person asked to see all the items.
    func seeAllTapped() {
        log.info("seeAllTapped")
    }

    /// A person asked to see all the items from the count over the last picture.
    func overflowTapped() {
        log.info("overflowTapped")
    }
}

/// A strip's picture side and the space between its pictures where it's drawn: the thumbnail strip tokens over the
/// theme's, at the density there.
struct ThumbnailStripMetrics: Hashable {
    /// Each picture's side, never under the minimum tap area.
    let side: CGFloat
    /// The space between pictures.
    let spacing: CGFloat

    /// A strip's metrics with `tokens` in `theme`.
    init(_ tokens: ThumbnailStripTokens, in theme: ResolvedTheme) {
        side = ThumbnailStripLook.side(tokens.side, in: theme)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
    }
}
