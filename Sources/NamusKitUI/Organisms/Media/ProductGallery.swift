import NamusKitCore
import SwiftUI

/// The photos and videos of a product or a listing, with a view that turns it round and a model to see in a room:
/// pages a person swipes through, a strip of small pictures under them that jumps to one, and a photo opened full
/// screen to zoom into.
///
/// The app gives the pictures, as ``GalleryItem``s, and the index of the one showing, which moves both ways: a swipe,
/// a tap on the indicator or on a small picture changes it, and the app may set it. A tap on a photo shows the
/// pictures full screen in a ``MediaViewer``, from that one, to zoom into and swipe between, with their small pictures
/// under them to jump to one, and its X button, a swipe down or VoiceOver's escape closes it; the page shown full
/// screen is the one showing after. A tap on a video asks the
/// app to play it, through `onPlayVideo`; without it, a video's frame shows full screen as a photo does. Full screen
/// plays nothing, even given `onPlayVideo`: a video swiped to there shows as its frame. A turntable's page carries the
/// 360° symbol, and a tap shows it full screen as a ``Turntable``, which a drag turns: there the pages hold still, and
/// the small pictures, the indicator or the X button move on. A model's page carries the AR symbol, and a tap asks the
/// app to open it, through `onOpenModel`, in its own viewer, such as AR Quick Look; without it, and full screen, a
/// model shows as its picture. A hidden item, one the person may not see yet, opens full screen with its lock, as a
/// hidden photo does, never asking the app to play or open it. With one picture there's no strip.
///
/// ```swift
/// @State private var page = 0
///
/// ProductGallery(product.media, selection: $page) { index in
///     player.play(product.media[index])
/// } onOpenModel: { index in
///     quickLook.open(product.media[index])
/// }
/// .aspectRatio(1, contentMode: .fit)
/// ```
///
/// - States: one picture or many; a photo, a video, a turntable or a model; shown full screen, a turntable's frames
///   loading there; hidden pictures, which show a lock.
/// - Interactions: a swipe across the pages; a tap on the indicator or a small picture, either of which plays the
///   theme's selection haptic as it changes the page, while the strip scrolls to keep the picture showing in view; a
///   tap on a page, or VoiceOver's activation, opens a photo or a turntable full screen, plays a video or opens a
///   model; pinch, double tap, pan and swipe down full screen, and a drag that turns a turntable.
///
/// VoiceOver reads the pages as a group named "Photos", holding the page showing as a button, read by its kind, then
/// its image's label, why it doesn't show yet and a video's length: "Photo, Front of the shoe", "Video, 42 seconds",
/// "Photo, Hidden"; a turntable and a model by the app's words in place of the kind, "360-degree view, The shoe from
/// the front"; then the indicator, "Page, 2 of 7"; then each small picture as a button read the same way, with
/// its place, "Photo, Front of the shoe, 2 of 7", the one showing as selected. Full screen, it reads as the
/// ``MediaViewer`` does. The space between the pages and the strip, and the strip's pictures, come from
/// ``ProductGalleryTokens``; the strip scrolls sideways and starts at the leading edge, so it mirrors in right-to-left
/// languages, as the pages do.
///
/// It writes to the log under "ui.product-gallery": at info a small picture tapped, a video a person asked to play and
/// a model a person asked to open, with their index; at notice the photos shown full screen, with the index, and
/// closed again. Its pages, indicator, pictures and zoom write their own, and the viewer full screen its small
/// pictures tapped. Never a picture's identifier, what it shows or the app's words; each page writes the kind it
/// opened, as a ``MediaThumbnail`` does.
///
/// Don't use it for photos in a conversation, which open one at a time: that's ``MediaThumbnail``. Don't use it for a
/// person's profile photos, which may be hidden until allowed.
///
/// - Made of: a ``Carousel`` of ``MediaThumbnail`` pages, a strip of ``LoadedImage`` buttons each marked with an
///   ``Icon`` of its kind's mark, and, full screen, a ``MediaViewer``, a turntable's page a ``Turntable``.
/// - Used by: an app's product and listing pages.
public struct ProductGallery: View {
    private let items: [GalleryItem]
    private let selection: Binding<Int>
    private let onPlayVideo: ((Int) -> Void)?
    private let onOpenModel: ((Int) -> Void)?

    /// Creates a gallery.
    ///
    /// - Parameters:
    ///   - items: The photos, videos, turntables and models, in the order they show.
    ///   - selection: The index of the one showing, from 0.
    ///   - onPlayVideo: Plays the video at an index, as the app plays videos; nil, the default, shows a video's frame
    ///     full screen as a photo.
    ///   - onOpenModel: Opens the model at an index in the app's own viewer, such as AR Quick Look; nil, the default,
    ///     shows a model's picture full screen as a photo.
    public init(
        _ items: [GalleryItem],
        selection: Binding<Int>,
        onPlayVideo: ((Int) -> Void)? = nil,
        onOpenModel: ((Int) -> Void)? = nil
    ) {
        self.items = items
        self.selection = selection
        self.onPlayVideo = onPlayVideo
        self.onOpenModel = onOpenModel
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isFullScreen = false
    /// The pages a person moved to with a tap on a small picture, which the selection haptic follows.
    @State private var moves = PositionMoves()

    /// The pages, the strip and, while open, the photos full screen.
    public var body: some View {
        let metrics = ProductGalleryMetrics(theme.components.productGallery, in: theme)
        let events = ProductGalleryEvents(log: log)
        let shown = CarouselLook.shown(selection.wrappedValue, count: items.count)
        VStack(spacing: metrics.spacing) {
            Carousel(Text(KitWords.photos), items, selection: selection) { item in
                MediaThumbnail(item.image, preview: item.preview, kind: item.kind) {
                    ProductGalleryLook.open(
                        item,
                        in: items,
                        onPlayVideo: onPlayVideo,
                        onOpenModel: onOpenModel,
                        events: events
                    ) {
                        isFullScreen = true
                    }
                }
            }
            if items.count > 1 {
                ThumbnailRow(
                    items: items,
                    selection: shown,
                    side: metrics.thumbnailSide,
                    spacing: metrics.thumbnailSpacing
                ) { index in
                    ProductGalleryLook.tapThumbnail(index, selection: selection, events: events, moves: &moves)
                }
            }
        }
        .haptic(.selection, trigger: moves)
        .presentsFullScreen(isPresented: $isFullScreen) {
            events.fullScreenDismissed()
        } content: {
            MediaViewer(gallery: items, selection: selection) {
                isFullScreen = false
            }
        }
    }
}

#Preview("Product gallery") {
    @Previewable @State var page = 0
    let items = [
        GalleryItem(id: "front", image: ImageReference(id: "front", accessibilityLabel: Text(verbatim: "Front"))),
        GalleryItem(id: "side", image: ImageReference(id: "side")),
        GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42))),
        GalleryItem(
            id: "spin",
            image: ImageReference(id: "spin-0"),
            kind: .turntable(
                frames: (0..<8).map { ImageReference(id: "spin-\($0)") },
                label: Text(verbatim: "360-degree view")
            )
        ),
        GalleryItem(
            id: "room",
            image: ImageReference(id: "room"),
            kind: .model(label: Text(verbatim: "View in your room"))
        )
    ]
    ThemesPreview {
        ProductGallery(items, selection: $page) { _ in } onOpenModel: { _ in }
            .frame(width: 320, height: 420)
    }
}
