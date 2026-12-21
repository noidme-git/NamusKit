import NamusKitCore
import SwiftUI

/// Photos and videos sent together, as one album in a conversation: two side by side, three as one over two, and four
/// or more two by two, with the count of the rest over the last tile, "+3". A tap on a tile opens that item, such as
/// in a ``MediaViewer`` at its place among them.
///
/// The app passes the album's items, as it passes them to the viewer, and opens the one tapped. Every tile is a
/// ``MediaThumbnail``, which fills its place in the album; the rows are half as tall as the album is wide, so the
/// album keeps one shape whatever the pictures' own.
///
/// ```swift
/// MediaMosaic(message.album) { index in
///     openViewer(message.album, at: index)
/// }
/// ```
///
/// - States: two, three, four, or more than four items, the last of four tiles then counting the rest. Photos,
///   videos, or both.
/// - Interactions: a tap on a tile, or VoiceOver's activation of it, runs `onOpen` with its position; the count opens
///   the fourth item, from which the viewer reaches the rest.
///
/// VoiceOver reads the album as a group named by how many there are, "4 photos", "2 videos" or "5 photos and videos";
/// in it, each tile as the thumbnail's own button, and after the last tile, "3 more". It mirrors in right-to-left
/// languages, the first item at the leading edge; the count grows with Dynamic Type. The space between the tiles
/// comes from ``MediaMosaicTokens``.
///
/// It writes to the log under "ui.media-mosaic", at info, each tap with the tile's position; never an item's identifier
/// or what it shows. Each tile writes its own.
///
/// Don't use it for one photo, which is a ``MediaThumbnail`` alone, or for a conversation's whole media, which is a
/// grid.
///
/// - Made of: ``MediaThumbnail``s in rows, and the count of the rest in a text role on the theme's surface over media.
/// - Used by: an app's message bubbles for photos and videos sent together.
public struct MediaMosaic: View {
    private let items: [GalleryItem]
    private let onOpen: (Int) -> Void

    /// Creates an album.
    ///
    /// - Parameters:
    ///   - items: The photos and videos sent together, in order; the first four show.
    ///   - onOpen: What a tap on a tile does, given the position of its item in `items`.
    public init(_ items: [GalleryItem], onOpen: @escaping (Int) -> Void) {
        self.items = items
        self.onOpen = onOpen
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The album.
    public var body: some View {
        let spacing = MediaMosaicSpacing(theme.components.mediaMosaic, in: theme).spacing
        let events = MediaMosaicEvents(log: log)
        let hidden = MediaMosaicLook.hidden(count: items.count)
        VStack(spacing: spacing) {
            // Each row is known by the item that leads it, each tile by its item.
            ForEach(MediaMosaicLook.tiles(items), id: \.first?.id) { row in
                // Each row half as tall as the album is wide, whatever the pictures' shapes.
                Color.clear
                    .aspectRatio(2, contentMode: .fit)
                    .overlay {
                        HStack(spacing: spacing) {
                            ForEach(row) { tile in
                                let isLast = tile.index == MediaMosaicLook.shownMost - 1
                                thumbnail(tile, hidden: isLast ? hidden : 0, events: events)
                            }
                        }
                    }
            }
        }
        .viewAccessibility(MediaMosaicLook.accessibility(items))
    }

    /// The thumbnail of `tile`'s item, with the count of the `hidden` rest over it where there are some.
    private func thumbnail(
        _ tile: MediaMosaicLook.Tile<GalleryItem>,
        hidden: Int,
        events: MediaMosaicEvents
    ) -> some View {
        let item = tile.item
        let pictureShape = LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)
        return MediaThumbnail(item.image, preview: item.preview, kind: item.kind) {
            MediaMosaicLook.open(tile.index, events: events, onOpen: onOpen)
        }
        .overlay {
            if hidden > 0 {
                // A tap on the count reaches the thumbnail under it. The count sits on the picture: where the theme
                // raises its surface, the shadow ends at the tile's edge.
                Text(KitWords.overflow(hidden))
                    .textLook(TextLook(.title, usesMonospacedDigits: true, coloring: .inherited))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .surface(.overlayOnMedia, in: pictureShape)
                    .clipShape(pictureShape)
                    .allowsHitTesting(false)
                    .viewAccessibility(MediaMosaicLook.moreAccessibility(hidden: hidden))
            }
        }
    }
}

#Preview("Media mosaic") {
    let photos = (0..<6).map { GalleryItem(id: "photo-\($0)", image: nil) }
    let nothing: (Int) -> Void = { _ in }
    ThemesPreview {
        VStack(spacing: 16) {
            MediaMosaic(Array(photos.prefix(2)), onOpen: nothing)
            MediaMosaic(Array(photos.prefix(3)), onOpen: nothing)
            MediaMosaic(photos, onOpen: nothing)
        }
        .frame(width: 260)
    }
}
