import SwiftUI

/// Pictures shown full screen: the one showing as a ``ZoomableImage`` to pinch, double tap and pan, its X button, and
/// the strip of small pictures to show another.
///
/// Its owner keeps which picture shows and writes what people do: a tap on a small picture asks it, through `choose`,
/// to show that one. The X button, a swipe down on the picture and VoiceOver's escape, from any of its parts, run
/// `close`. With one picture there's no strip. Its background fills the screen, under the status bar and the home
/// indicator too.
///
/// Internal: ``ProductGallery`` and ``ReviewRow`` open their pictures in it, until a viewer with captions and actions
/// takes its place for both.
struct GalleryViewer: View {
    /// The pictures, in order.
    let items: [GalleryItem]
    /// The index of the picture showing.
    let selection: Int
    /// Each small picture's side.
    let thumbnailSide: CGFloat
    /// The space between small pictures.
    let thumbnailSpacing: CGFloat
    /// The space between the picture, the strip and the screen's edges.
    let spacing: CGFloat
    /// Asked to show the picture at an index: the owner writes it and shows it.
    let choose: (Int) -> Void
    /// Closes the viewer.
    let close: () -> Void

    var body: some View {
        let shown = CarouselLook.shown(selection, count: items.count)
        VStack(spacing: spacing) {
            if items.indices.contains(shown) {
                ZoomableImage(items[shown].image, preview: items[shown].preview, onDismiss: close)
                    .id(items[shown].id)
            }
            if items.count > 1 {
                ThumbnailStrip(
                    items: items,
                    selection: shown,
                    side: thumbnailSide,
                    spacing: thumbnailSpacing,
                    open: choose
                )
                .padding(.horizontal, spacing)
            }
        }
        .padding(.vertical, spacing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            IconButton(Text(KitWords.close), systemImage: "xmark", style: .floating, action: close)
                .padding(spacing)
        }
        .surface(.background, extendingInto: .all)
        .viewAccessibility(GalleryViewerLook.accessibility) { (_: GalleryViewerLook.Action) in
            close()
        }
    }
}

/// What VoiceOver hears of the pictures shown full screen.
enum GalleryViewerLook {
    /// What VoiceOver's escape asks of the viewer.
    enum Action: Hashable, Sendable {
        /// Close.
        case close
    }

    /// A group of the picture, its strip and its X button, which VoiceOver's escape from any of them closes.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(Action.close)
    )
}
