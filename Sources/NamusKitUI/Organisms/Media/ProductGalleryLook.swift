import NamusKitCore
import SwiftUI

/// What a product gallery is called, what a tap on a page does, and what a tap on a small picture does.
enum ProductGalleryLook {
    /// What a tap on a page does.
    enum Opening: Equatable {
        /// Asks the app to play the video.
        case playVideo
        /// Shows the photos full screen, from this one.
        case showFullScreen
    }

    /// "Photos": VoiceOver's name for a gallery's pages.
    static var titleWords: LocalizedStringResource {
        LocalizedStringResource(
            "Photos",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the photos and videos of a product or a listing that a person swipes through \
                one at a time.
                """
        )
    }

    /// What a tap on `item`'s page does: a video plays where the app can play it; anything else, or a video the app
    /// can't play, shows full screen.
    static func opening(_ item: GalleryItem, canPlayVideo: Bool) -> Opening {
        item.kind.isVideo && canPlayVideo ? .playVideo : .showFullScreen
    }

    /// What a tap on the small picture at `index` does: writes it, then shows that picture.
    static func tapThumbnail(_ index: Int, selection: Binding<Int>, events: ProductGalleryEvents) {
        events.thumbnailTapped(index: index)
        if selection.wrappedValue != index {
            selection.wrappedValue = index
        }
    }
}

/// The lengths a product gallery is drawn with, from its tokens over the theme.
struct ProductGalleryMetrics: Hashable {
    /// The space between the pages and the strip of small pictures.
    let spacing: CGFloat
    /// The side of each small picture.
    let thumbnailSide: CGFloat
    /// The space between small pictures.
    let thumbnailSpacing: CGFloat

    /// The metrics of a gallery with `tokens` in `theme`.
    init(_ tokens: ProductGalleryTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        thumbnailSide = TokenSafety.spacing(tokens.thumbnailSide, in: theme, standard: theme.sizes.controlSide(.large))
        thumbnailSpacing = TokenSafety.spacing(tokens.thumbnailSpacing, in: theme, standard: theme.spacing.xSmall)
    }
}

/// What a product gallery writes to the log, under "ui.product-gallery": small pictures tapped, videos a person asked
/// to play, and the photos shown full screen and closed, by index. Never a picture's identifier or what it shows.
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

    /// The photos showed full screen, from the one at `index`.
    func fullScreenShown(index: Int) {
        log.notice("fullScreenShown index=\(index)")
    }

    /// The photos shown full screen closed.
    func fullScreenDismissed() {
        log.notice("fullScreenDismissed")
    }
}
