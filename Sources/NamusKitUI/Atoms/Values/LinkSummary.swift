import SwiftUI

/// What a link's preview shows: where it goes, and the page's title, description and picture, as the app found them.
///
/// The kit never fetches a page: the app builds the preview, or shows none. The host the card names always comes from
/// the ``destination``, never from the page, so a preview can't claim to go somewhere it doesn't. A page's title and
/// description are someone else's words: pass them with `Text(verbatim:)`.
///
/// ```swift
/// if let destination = LinkDestination(url: url) {
///     LinkSummary(
///         destination: destination,
///         title: Text(verbatim: page.title),
///         image: ImageReference(id: page.imageID)
///     )
/// }
/// ```
public struct LinkSummary: Sendable, Equatable {
    /// Where the link goes.
    public var destination: LinkDestination
    /// The page's title; nil for none.
    public var title: Text?
    /// The page's description; nil for none.
    public var detail: Text?
    /// The page's picture, loaded through the app's ``ImageLoader``; nil for none.
    public var image: ImageReference?

    /// Creates a link's preview.
    ///
    /// - Parameters:
    ///   - destination: Where the link goes.
    ///   - title: The page's title; none by default.
    ///   - detail: The page's description; none by default.
    ///   - image: The page's picture; none by default.
    public init(destination: LinkDestination, title: Text? = nil, detail: Text? = nil, image: ImageReference? = nil) {
        self.destination = destination
        self.title = title
        self.detail = detail
        self.image = image
    }
}
