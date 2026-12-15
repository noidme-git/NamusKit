import NamusKitCore
import SwiftUI

/// The photos and videos of a product or a listing: pages a person swipes through, a strip of small pictures under
/// them that jumps to one, and a photo opened full screen to zoom into.
///
/// The app gives the pictures, as ``GalleryItem``s, and the index of the one showing, which moves both ways: a swipe,
/// a tap on the indicator or on a small picture changes it, and the app may set it. A tap on a photo shows it full
/// screen, as a ``ZoomableImage`` the person pinches, double taps and pans, with the strip to change photos, and
/// closes with its X button, a swipe down or VoiceOver's escape; the page shown full screen is the one showing after.
/// A tap on a video asks the app to play it, through `onPlayVideo`; without it, a video's frame shows full screen as a
/// photo does. With one picture there's no strip.
///
/// ```swift
/// @State private var page = 0
///
/// ProductGallery(product.media, selection: $page) { index in
///     player.play(product.media[index])
/// }
/// .aspectRatio(1, contentMode: .fit)
/// ```
///
/// - States: one picture or many; a photo or a video; shown full screen; hidden pictures, which show a lock.
/// - Interactions: a swipe across the pages; a tap on the indicator or a small picture; a tap on a page, or VoiceOver's
///   activation, opens a photo full screen or plays a video; pinch, double tap, pan and swipe down full screen.
///
/// VoiceOver reads the pages as a group named "Photos", holding the page showing, read as its kind, "Photo", or
/// "Video, 42 seconds", as a button; then the indicator, "Page, 2 of 7"; then each small picture as a button, by its
/// image's own label or its kind, with its place, "2 of 7", the one showing as selected. Full screen, the picture is
/// adjustable to zoom and Escape closes it. The space between the pages and the strip, and the strip's pictures, come
/// from ``ProductGalleryTokens``; the strip scrolls sideways and starts at the leading edge, so it mirrors in
/// right-to-left languages, as the pages do.
///
/// It writes to the log under "ui.product-gallery": at info a small picture tapped and a video a person asked to play,
/// with their index; at notice the photos shown full screen, with the index, and closed again. Its pages, indicator,
/// pictures and zoom write their own. Never a picture's identifier or what it shows.
///
/// Don't use it for photos in a conversation, which open one at a time: that's ``MediaThumbnail``. Don't use it for a
/// person's profile photos, which may be hidden until allowed.
///
/// - Made of: a ``Carousel`` of ``MediaThumbnail`` pages, a strip of ``LoadedImage`` buttons each marked with an
///   ``Icon`` while it's a video, and, full screen, a ``ZoomableImage`` with an ``IconButton`` to close it.
/// - Used by: an app's product and listing pages.
public struct ProductGallery: View {
    private let items: [GalleryItem]
    private let selection: Binding<Int>
    private let onPlayVideo: ((Int) -> Void)?

    /// Creates a gallery.
    ///
    /// - Parameters:
    ///   - items: The photos and videos, in the order they show.
    ///   - selection: The index of the one showing, from 0.
    ///   - onPlayVideo: Plays the video at an index, as the app plays videos; nil, the default, shows a video's frame
    ///     full screen as a photo.
    public init(_ items: [GalleryItem], selection: Binding<Int>, onPlayVideo: ((Int) -> Void)? = nil) {
        self.items = items
        self.selection = selection
        self.onPlayVideo = onPlayVideo
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isFullScreen = false

    /// The pages, the strip and, while open, the photos full screen.
    public var body: some View {
        let metrics = ProductGalleryMetrics(theme.components.productGallery, in: theme)
        let events = ProductGalleryEvents(log: log)
        let shown = CarouselLook.shown(selection.wrappedValue, count: items.count)
        VStack(spacing: metrics.spacing) {
            Carousel(Text(ProductGalleryLook.titleWords), items, selection: selection) { item in
                MediaThumbnail(item.image, preview: item.preview, kind: item.kind) {
                    open(item, events: events)
                }
            }
            if items.count > 1 {
                ThumbnailStrip(
                    items: items,
                    selection: shown,
                    side: metrics.thumbnailSide,
                    spacing: metrics.thumbnailSpacing
                ) { index in
                    ProductGalleryLook.tapThumbnail(index, selection: selection, events: events)
                }
            }
        }
        .presentsFullScreen(isPresented: $isFullScreen) {
            events.fullScreenDismissed()
        } content: {
            ProductGalleryViewer(items: items, selection: selection, metrics: metrics, events: events) {
                isFullScreen = false
            }
        }
    }

    /// What a tap on `item`'s page does: plays a video where the app can, else shows the photos full screen.
    private func open(_ item: GalleryItem, events: ProductGalleryEvents) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        switch ProductGalleryLook.opening(item, canPlayVideo: onPlayVideo != nil) {
        case .playVideo:
            events.videoTapped(index: index)
            onPlayVideo?(index)
        case .showFullScreen:
            events.fullScreenShown(index: index)
            isFullScreen = true
        }
    }
}

/// The photos full screen: the one showing as a ``ZoomableImage``, its X button, and the strip to change photos.
///
/// Internal: the gallery's own full-screen view, until a viewer with captions and actions takes its place.
struct ProductGalleryViewer: View {
    let items: [GalleryItem]
    let selection: Binding<Int>
    let metrics: ProductGalleryMetrics
    let events: ProductGalleryEvents
    let close: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shown = CarouselLook.shown(selection.wrappedValue, count: items.count)
        VStack(spacing: metrics.spacing) {
            if items.indices.contains(shown) {
                ZoomableImage(items[shown].image, preview: items[shown].preview, onDismiss: close)
                    .id(items[shown].id)
            }
            if items.count > 1 {
                ThumbnailStrip(
                    items: items,
                    selection: shown,
                    side: metrics.thumbnailSide,
                    spacing: metrics.thumbnailSpacing
                ) { index in
                    ProductGalleryLook.tapThumbnail(index, selection: selection, events: events)
                }
                .padding(.horizontal, metrics.spacing)
            }
        }
        .padding(.vertical, metrics.spacing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            IconButton(Text(KitWords.close), systemImage: "xmark", style: .floating, action: close)
                .padding(metrics.spacing)
        }
        .surface(.background)
    }
}

#Preview("Product gallery") {
    @Previewable @State var page = 0
    let items = [
        GalleryItem(id: "front", image: ImageReference(id: "front", accessibilityLabel: Text(verbatim: "Front"))),
        GalleryItem(id: "side", image: ImageReference(id: "side")),
        GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42)))
    ]
    ThemesPreview {
        ProductGallery(items, selection: $page) { _ in }
            .frame(width: 320, height: 420)
    }
}
