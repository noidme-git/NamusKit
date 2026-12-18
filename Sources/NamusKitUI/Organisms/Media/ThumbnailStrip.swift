import NamusKitCore
import SwiftUI

/// A row of small square pictures that scrolls sideways, each a button that opens its picture: the photos under a
/// gallery's pages, with the one showing ringed in the accent, or the photos under a review.
///
/// Each picture loads through ``LoadedImage``, and a video's carries a small play mark, sized to the picture rather
/// than to the text and cut at its edge, so it never covers more than its picture. Each picture is drawn at least
/// ``HitArea/minimumSize`` on a side, the side ``ThumbnailStripLook/side(_:in:)`` gives, so the picture drawn is the
/// area it takes taps over: the scroll view cuts taps at its edges, and an area grown past a picture would overlap its
/// neighbour's. When the picture showing changes, the strip scrolls the least it can to show it whole, in the theme's
/// standard motion, as a carousel moves to its page.
///
/// VoiceOver reads each picture as one button, as ``GalleryItemReading`` reads a photo or a video, by its kind, then
/// its image's label, why it doesn't show yet and a video's length, then its place among them: "Photo, Front of the
/// shoe, 2 of 7", "Video, 42 seconds, 3 of 7", "Photo, Hidden, 4 of 7"; the one showing as selected, so the ring is
/// never the only sign of it. A picture whose load failed reads "Couldn't load", and its "Try Again" loads it again.
///
/// It writes nothing itself: the view it's in writes each tap under its own category, by index, and a picture writes
/// its own loads and retries.
///
/// Internal: ``ProductGallery`` and ``ReviewRow`` share it, so a picture's strip looks, reads and opens one way.
struct ThumbnailStrip: View {
    /// The pictures, in order.
    let items: [GalleryItem]
    /// The index of the picture showing, ringed, read as selected and kept in view; nil where none is, as under a
    /// review.
    let selection: Int?
    /// Each picture's side, from ``ThumbnailStripLook/side(_:in:)``.
    let side: CGFloat
    /// The space between pictures.
    let spacing: CGFloat
    /// Opens the picture at an index.
    let open: (Int) -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shown = ThumbnailStripLook.shownID(selection, in: items)
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: spacing) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ThumbnailStripButton(
                            item: item,
                            index: index,
                            count: items.count,
                            isSelected: index == selection,
                            side: side,
                            open: open
                        )
                        .id(item.id)
                    }
                }
            }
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

/// One picture of the strip: the image, a video's play mark cut at the picture's edge, and the ring while it's the one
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
                if item.kind.isVideo {
                    ThumbnailStripPlayMark()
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

/// A video's play mark on a strip's picture: the symbol fitted to ``ThumbnailStripLook/playMarkSide``, on the theme's
/// surface over media. It doesn't grow with the text, as the picture under it doesn't.
private struct ThumbnailStripPlayMark: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Icon(systemImage: "play.fill", coloring: .inherited, sizing: .fitted)
            .frame(width: ThumbnailStripLook.playMarkSide, height: ThumbnailStripLook.playMarkSide)
            .padding(theme.spacing.xxSmall)
            .surface(.overlayOnMedia, in: Circle())
            .viewAccessibility(.hidden)
    }
}

/// How big a strip's pictures and play marks are, which picture it keeps in view, and what each picture reads as.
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
}
