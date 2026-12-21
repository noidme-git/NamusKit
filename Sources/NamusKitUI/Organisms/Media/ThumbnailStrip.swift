import NamusKitCore
import SwiftUI

/// A section's photos and videos in a row that scrolls sideways, under a heading with how many there are and See all:
/// a conversation's "Media, links and docs 24", a review's photos or a profile's.
///
/// ```swift
/// ThumbnailStrip("Media, links and docs", count: 24, items: latest) { open($0) } onSeeAll: { showAllMedia() }
/// ThumbnailStrip("Photos", items: photos) { open($0) }
/// ```
///
/// The app passes the items as ``GalleryItem``s, in the order they show, and how many there are in all, which may be
/// more than it passes, such as 24 where it passes the latest ten; where it gives no count the heading counts the items
/// passed, and it never counts fewer. Each picture loads through ``LoadedImage`` as it comes near the screen, so a long
/// row loads only those in view, and is a square button that opens it through `onOpen`, by its identifier; a video's
/// carries a small play mark. See all shows at the heading's trailing edge only where the app gives `onSeeAll`, for a
/// screen of every item. Where it does, and there are more items than it shows, the last picture shows dimmed under the
/// count of the rest, "+21" where it shows 3 of 24, and a tap on it runs See all too. With no items it draws nothing,
/// not even its heading.
///
/// - States: empty, which draws nothing; some items; more items than it shows, which its count says, and with See all
///   the count of the rest over its last picture.
/// - Interactions: open a picture; See all, from the heading or the count over the last picture.
///
/// VoiceOver reads the title and count as one heading, "Media, links and docs, 24", then See all as a button, then each
/// picture as one button, by its kind, its image's label, why it doesn't show yet and a video's length, as a photo or a
/// video reads anywhere in the kit, then its place among the pictures: "Photo, A beach at dusk, 1 of 3", "Video, 42
/// seconds, 3 of 3". A picture whose load failed reads "Couldn't load", and its "Try Again" loads it again. The last
/// picture under the count of the rest reads as one button, "21 more", which runs See all. At the accessibility text
/// sizes the heading wraps and puts See all under the title; the pictures keep their side, at least
/// ``HitArea/minimumSize``, and the count over the last keeps its size with them. The row starts at the leading edge,
/// so it mirrors in right-to-left languages, the count of the rest at its trailing end. The pictures' side and the
/// space between them come from ``ThumbnailStripTokens``, their corners from the loaded image's.
///
/// It writes to the log under "ui.thumbnail-strip", at info: each picture opened, by its place, See all, and the count
/// over the last picture tapped, by touch or by VoiceOver, Voice Control or Full Keyboard Access alike. Never its
/// title, an item's identifier or what a picture shows; its heading writes its own action, and each picture its loads
/// and retries.
///
/// Don't use it for every photo and video of a conversation: that's a ``MediaGrid``. Don't use it for a product's
/// photos to swipe through: that's a ``ProductGallery``.
///
/// - Made of: a ``SectionHeader`` with a count and See all, over a row that scrolls sideways of ``LoadedImage``
///   buttons, a video's marked with an ``Icon`` on the surface over media, and the count of the rest over the last
///   one, in a text role on the surface over media.
/// - Used by: an app's contact and group info, reviews and profiles.
public struct ThumbnailStrip: View {
    private let title: Text
    private let count: Int?
    private let items: [GalleryItem]
    private let onOpen: (GalleryItem.ID) -> Void
    private let onSeeAll: (() -> Void)?

    /// Creates a strip titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the items are, such as "Media, links and docs".
    ///   - count: How many items there are in all, which may be more than `items`; nil to count `items`.
    ///   - items: The photos and videos the strip shows, in order.
    ///   - onOpen: Opens the item with an identifier, which a person tapped.
    ///   - onSeeAll: Shows every item; with it, the heading has See all.
    public init(
        _ titleKey: LocalizedStringKey,
        count: Int? = nil,
        items: [GalleryItem],
        onOpen: @escaping (GalleryItem.ID) -> Void,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.init(Text(titleKey), count: count, items: items, onOpen: onOpen, onSeeAll: onSeeAll)
    }

    /// Creates a strip titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        count: Int? = nil,
        items: [GalleryItem],
        onOpen: @escaping (GalleryItem.ID) -> Void,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.init(Text(titleResource), count: count, items: items, onOpen: onOpen, onSeeAll: onSeeAll)
    }

    /// Creates a strip titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        count: Int? = nil,
        items: [GalleryItem],
        onOpen: @escaping (GalleryItem.ID) -> Void,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.init(Text(title), count: count, items: items, onOpen: onOpen, onSeeAll: onSeeAll)
    }

    /// Creates a strip titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: What the items are.
    ///   - count: How many items there are in all, which may be more than `items`; nil to count `items`.
    ///   - items: The photos and videos the strip shows, in order.
    ///   - onOpen: Opens the item with an identifier, which a person tapped.
    ///   - onSeeAll: Shows every item; with it, the heading has See all.
    public init(
        _ title: Text,
        count: Int? = nil,
        items: [GalleryItem],
        onOpen: @escaping (GalleryItem.ID) -> Void,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.title = title
        self.count = count
        self.items = items
        self.onOpen = onOpen
        self.onSeeAll = onSeeAll
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The heading over the pictures; nothing without items.
    public var body: some View {
        if !items.isEmpty {
            let metrics = ThumbnailStripMetrics(theme.components.thumbnailStrip, in: theme)
            let events = ThumbnailStripEvents(log: log)
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                SectionHeader(
                    title,
                    count: ThumbnailStripLook.count(count, shown: items.count),
                    actionTitle: onSeeAll.map { _ in Text(ThumbnailStripLook.seeAllWords) },
                    action: onSeeAll.map { onSeeAll in
                        { ThumbnailStripLook.seeAll(events: events, onSeeAll: onSeeAll) }
                    }
                )
                ThumbnailRow(
                    items: items,
                    selection: nil,
                    side: metrics.side,
                    spacing: metrics.spacing,
                    more: more(events: events)
                ) { index in
                    ThumbnailStripLook.open(index, in: items, events: events, onOpen: onOpen)
                }
            }
        }
    }

    /// The count of the items past those shown, over the last picture, which runs See all; nil without See all, or
    /// where every item shows.
    private func more(events: ThumbnailStripEvents) -> ThumbnailRowMore? {
        guard let onSeeAll, let more = ThumbnailStripLook.more(count: count, shown: items.count) else { return nil }
        return ThumbnailRowMore(count: more) {
            ThumbnailStripLook.openMore(events: events, onSeeAll: onSeeAll)
        }
    }
}

#Preview("Thumbnail strip") {
    ThemesPreview {
        ThumbnailStrip(
            String("Media, links and docs"),
            count: 24,
            items: (0..<6).map { GalleryItem(id: "photo-\($0)", image: ImageReference(id: "photo-\($0)")) },
            onOpen: { _ in },
            onSeeAll: {}
        )
        .frame(width: 320)
        ThumbnailStrip(
            String("Photos"),
            items: [GalleryItem(id: "clip", image: nil, kind: .video(length: .seconds(42)))],
            onOpen: { _ in }
        )
        .frame(width: 320)
    }
}
