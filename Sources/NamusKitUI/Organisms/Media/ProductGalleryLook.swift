import NamusKitCore
import SwiftUI

/// What a tap on a product gallery's page does, and what a tap on a small picture does. VoiceOver calls its pages by
/// the kit's "Photos" (``KitWords/photos``), as a profile's photos are called.
enum ProductGalleryLook {
    /// What a tap on `item`'s page does, by the item's one rule (``GalleryItem/opening(canPlayVideo:canOpenModel:)``):
    /// a video the app plays is written and asked of `onPlayVideo`, and a model the app opens is written and asked of
    /// `onOpenModel`, each by its index among `items`; anything else, a turntable among them, is written and shows full
    /// screen, through `showFullScreen`, from that index. An item no longer among `items` opens nothing.
    static func open(
        _ item: GalleryItem,
        in items: [GalleryItem],
        onPlayVideo: ((Int) -> Void)?,
        onOpenModel: ((Int) -> Void)? = nil,
        events: ProductGalleryEvents,
        showFullScreen: () -> Void
    ) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        switch item.opening(canPlayVideo: onPlayVideo != nil, canOpenModel: onOpenModel != nil) {
        case .playVideo:
            events.videoTapped(index: index)
            onPlayVideo?(index)
        case .openModel:
            events.modelTapped(index: index)
            onOpenModel?(index)
        case .showFullScreen:
            events.fullScreenShown(index: index)
            showFullScreen()
        }
    }

    /// What a tap on the small picture at `index` does: writes it, then shows that picture, counting a move in
    /// `moves` for the selection haptic where that changes the page, as a tap on the indicator does.
    static func tapThumbnail(
        _ index: Int,
        selection: Binding<Int>,
        events: ProductGalleryEvents,
        moves: inout PositionMoves
    ) {
        events.thumbnailTapped(index: index)
        moves.move(selection, to: index)
    }
}

/// The lengths a product gallery is drawn with, from its tokens over the theme.
struct ProductGalleryMetrics: Hashable {
    /// The space between the pages and the strip of small pictures.
    let spacing: CGFloat
    /// The side of each small picture, never under the minimum tap area.
    let thumbnailSide: CGFloat
    /// The space between small pictures.
    let thumbnailSpacing: CGFloat

    /// The metrics of a gallery with `tokens` in `theme`.
    init(_ tokens: ProductGalleryTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        thumbnailSide = ThumbnailStripLook.side(tokens.thumbnailSide, in: theme)
        thumbnailSpacing = TokenSafety.spacing(tokens.thumbnailSpacing, in: theme, standard: theme.spacing.xSmall)
    }
}

/// What a product gallery writes to the log, under "ui.product-gallery": small pictures tapped, videos a person asked
/// to play, models a person asked to open, and the photos shown full screen and closed, by index. Never a picture's
/// identifier, what it shows or the app's words.
struct ProductGalleryEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.product-gallery"

    /// Events written to `log`, under the gallery's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the small picture at `index`.
    func thumbnailTapped(index: Int) {
        log.info("thumbnailTapped index=\(index)")
    }

    /// A person asked to play the video at `index`.
    func videoTapped(index: Int) {
        log.info("videoTapped index=\(index)")
    }

    /// A person asked to open the model at `index`.
    func modelTapped(index: Int) {
        log.info("modelTapped index=\(index)")
    }

    /// The photos showed full screen, from the one at `index`.
    func fullScreenShown(index: Int) {
        log.notice("fullScreenShown index=\(index)")
    }

    /// The photos shown full screen closed.
    func fullScreenDismissed() {
        log.notice("fullScreenDismissed")
    }
}
