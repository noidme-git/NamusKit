import NamusKitCore
import SwiftUI

/// A row of small square pictures that scrolls sideways, each a button that opens its picture: a ``ThumbnailStrip``'s
/// pictures under its heading, the photos under a gallery's pages, with the one showing ringed in the accent, or the
/// photos under a review.
///
/// Each picture loads through ``LoadedImage``, and a video's, a turntable's and a model's carries its kind's small
/// mark, the play mark, the 360° symbol or the AR symbol, sized to the picture rather than to the text and cut at its
/// edge, so it never covers more than its picture. Each picture is drawn at least
/// ``HitArea/minimumSize`` on a side, the side ``ThumbnailStripLook/side(_:in:)`` gives, so the picture drawn is the
/// area it takes taps over: the scroll view cuts taps at its edges, and an area grown past a picture would overlap its
/// neighbour's. When the picture showing changes, the strip scrolls the least it can to show it whole, in the theme's
/// standard motion, as a carousel moves to its page. It builds the pictures near the screen as it scrolls, so a strip
/// of a conversation's hundreds of items loads the few in view, not every one it's given.
///
/// VoiceOver reads each picture as one button, as ``GalleryItemReading`` reads a photo or a video, by its kind or the
/// app's words for a turntable or a model, then its image's label, why it doesn't show yet and a video's length, then
/// its place among them: "Photo, Front of the
/// shoe, 2 of 7", "Video, 42 seconds, 3 of 7", "Photo, Hidden, 4 of 7"; the one showing as selected, so the ring is
/// never the only sign of it. A picture whose load failed reads "Couldn't load", and its "Try Again" loads it again.
///
/// Given ``ThumbnailRowMore``, its last picture shows under the count of the items past those it shows, "+21", in
/// an ``OverflowCover``, and is one button that opens them all, read as "21 more": the picture under the count is
/// never opened by itself, so the others count without it, "1 of 2", "2 of 2", then "21 more".
///
/// It writes nothing itself: the view it's in writes each tap under its own category, by index, and a picture writes
/// its own loads and retries.
///
/// Internal: ``ThumbnailStrip``, ``ProductGallery`` and ``ReviewRow`` draw it, so a strip of pictures looks, reads and
/// opens one way wherever it is; its look is ``ThumbnailStripLook``'s.
package struct ThumbnailRow: View {
    /// The pictures, in order.
    let items: [GalleryItem]
    /// The index of the picture showing, ringed, read as selected and kept in view; nil where none is, as under a
    /// review.
    let selection: Int?
    /// Each picture's side, from ``ThumbnailStripLook/side(_:in:)``.
    let side: CGFloat
    /// The space between pictures.
    let spacing: CGFloat
    /// The count of the items past those shown, over the last picture, which opens them all; nil to show the last
    /// picture as the others.
    var more: ThumbnailRowMore?
    /// Opens the picture at an index.
    let open: (Int) -> Void

    @Environment(\.resolvedTheme) private var theme

    /// A row of `items` at `side`, `spacing` apart, `selection` ringed, with no count of more past them; `open` opens
    /// the picture at an index.
    package init(
        items: [GalleryItem],
        selection: Int?,
        side: CGFloat,
        spacing: CGFloat,
        open: @escaping (Int) -> Void
    ) {
        self.init(items: items, selection: selection, side: side, spacing: spacing, more: nil, open: open)
    }

    /// A row of `items`, with `more` over the last picture where there are more past it.
    init(
        items: [GalleryItem],
        selection: Int?,
        side: CGFloat,
        spacing: CGFloat,
        more: ThumbnailRowMore?,
        open: @escaping (Int) -> Void
    ) {
        self.items = items
        self.selection = selection
        self.side = side
        self.spacing = spacing
        self.more = more
        self.open = open
    }

    package var body: some View {
        let shown = ThumbnailStripLook.shownID(selection, in: items)
        let count = ThumbnailStripLook.pictureCount(items.count, hasMore: more != nil)
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: spacing) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Group {
                            if let more, index == items.count - 1 {
                                ThumbnailMoreButton(item: item, more: more, side: side)
                            } else {
                                ThumbnailStripButton(
                                    item: item,
                                    index: index,
                                    count: count,
                                    isSelected: index == selection,
                                    side: side,
                                    open: open
                                )
                            }
                        }
                        .id(item.id)
                    }
                }
            }
            // As tall as its pictures: a lazy row measures only those it has built, so it says its height itself.
            .frame(height: side)
            .scrollIndicators(.hidden)
            .onAppear {
                if let shown {
                    proxy.scrollTo(shown)
                }
            }
            .onChange(of: shown) { _, shown in
                guard let shown else { return }
                withAnimation(theme.motion.animation(.standard)) {
                    proxy.scrollTo(shown)
                }
            }
        }
    }
}

/// One picture of the strip as a button. It hears its picture's load, so it reads why the picture doesn't show yet and
/// offers to load it again: the picture's failed form is the placeholder alone, so the button keeps every tap.
private struct ThumbnailStripButton: View {
    let item: GalleryItem
    let index: Int
    let count: Int
    let isSelected: Bool
    let side: CGFloat
    let open: (Int) -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the picture's load is, as the picture reports it.
    @State private var picture = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the picture again.
    @State private var retries = 0

    var body: some View {
        let reading = GalleryItemReading(item, stage: picture, hasLoader: loader != nil)
        let accessibility = ThumbnailStripLook.accessibility(reading, at: index, of: count, isSelected: isSelected)
        Button {
            open(index)
        } label: {
            ThumbnailStripPicture(item: item, isSelected: isSelected, retries: retries)
                .frame(width: side, height: side)
        }
        .buttonStyle(MarkButtonStyle(focusShape: LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)))
        .hearsLoadedImage($picture)
        .viewAccessibility(accessibility) { (action: ThumbnailStripLook.Action) in
            switch action {
            case .open: open(index)
            case .retry: LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
            }
        }
    }
}

/// The count of the items past those a row of pictures shows, over its last picture, and what opening them does.
struct ThumbnailRowMore {
    /// How many items there are past those shown.
    let count: Int
    /// Opens every item, as the heading's See all does.
    let open: () -> Void
}

/// The row's last picture under the count of the items past it: one button that opens them all, read as "21 more".
/// The picture under the count is decoration, so its load is neither read nor tried again here.
private struct ThumbnailMoreButton: View {
    let item: GalleryItem
    let more: ThumbnailRowMore
    let side: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Button {
            more.open()
        } label: {
            ThumbnailStripPicture(item: item, isSelected: false, retries: 0)
                .overlay {
                    OverflowCover(count: more.count, look: ThumbnailStripLook.moreText)
                }
                .frame(width: side, height: side)
        }
        .buttonStyle(MarkButtonStyle(focusShape: LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)))
        .viewAccessibility(ThumbnailStripLook.moreAccessibility(more.count)) { (_: ThumbnailStripLook.Action) in
            more.open()
        }
    }
}

/// One picture of the strip: the image, its kind's mark cut at the picture's edge, and the ring while it's the one
/// showing.
struct ThumbnailStripPicture: View {
    /// The picture.
    let item: GalleryItem
    /// Whether it's the one showing, which the ring marks.
    let isSelected: Bool
    /// The times a person asked to load it again.
    let retries: Int

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let shape = LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)
        LoadedImage(item.image, preview: item.preview, failure: .placeholder, retries: retries)
            .overlay {
                if let symbol = item.kind.markSymbol {
                    ThumbnailStripMark(symbol: symbol)
                }
            }
            // The mark sits on the picture: anything it draws past the picture's edge is cut.
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(theme.palette.accent.text, lineWidth: theme.borders.emphasized.points(
                        displayScale: displayScale
                    ))
                    .opacity(isSelected ? 1 : 0)
            }
            .animation(theme.motion.animation(.quick), value: isSelected)
    }
}

/// A kind's mark on a strip's picture, a video's play mark, a turntable's 360° symbol or a model's AR symbol: the
/// symbol fitted to ``ThumbnailStripLook/markSide``, on the theme's surface over media. It doesn't grow with the
/// text, as the picture under it doesn't.
private struct ThumbnailStripMark: View {
    /// The kind's symbol, from ``GalleryItem/Kind/markSymbol``.
    let symbol: String

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Icon(systemImage: symbol, coloring: .inherited, sizing: .fitted)
            .frame(width: ThumbnailStripLook.markSide, height: ThumbnailStripLook.markSide)
            .padding(theme.spacing.xxSmall)
            .surface(.overlayOnMedia, in: Circle())
            .viewAccessibility(.hidden)
    }
}
