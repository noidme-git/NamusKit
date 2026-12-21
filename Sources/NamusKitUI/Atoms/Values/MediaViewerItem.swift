import SwiftUI

/// One photo or video a ``MediaViewer`` shows full screen, with what the viewer says about it: who sent or took it,
/// when, the words that came with it, and whether the person may take it out of the app.
///
/// The picture itself is a ``GalleryItem``, as a gallery holds it; the rest is what the viewer's bars show while the
/// item is the one showing. Everything but the picture is optional.
///
/// ```swift
/// let items = chat.media.map { media in
///     MediaViewerItem(
///         media.galleryItem,
///         author: Text(media.senderName),
///         date: media.sentAt,
///         caption: media.caption.map(Text.init),
///         access: media.isViewOnce ? .viewOnce : .open
///     )
/// }
/// ```
///
/// Pure value code: it writes nothing to the log. The viewer writes positions, never an item's words or identifier.
public struct MediaViewerItem: Sendable, Identifiable {
    /// What a person may do with an item beyond looking at it.
    public enum Access: Sendable, Hashable, CaseIterable {
        /// Anything the app offers, sharing and saving included.
        case open
        /// Nothing that takes it out of the app: no share, save or forward.
        case protected
        /// Seen once, alone, then gone: protected too, and shown with no other item to swipe to.
        case viewOnce
    }

    /// The picture, or the frame a video shows.
    public var media: GalleryItem
    /// Who sent or took it; nil for none.
    public var author: Text?
    /// When it was sent or taken; nil for none.
    public var date: Date?
    /// The words that came with it; nil for none.
    public var caption: Text?
    /// What a person may do with it beyond looking.
    public var access: Access

    /// The item's identity: its picture's.
    public var id: String {
        media.id
    }

    /// Creates an item for a media viewer.
    ///
    /// - Parameters:
    ///   - media: The picture, or the frame a video shows.
    ///   - author: Who sent or took it; none by default.
    ///   - date: When it was sent or taken; none by default.
    ///   - caption: The words that came with it; none by default.
    ///   - access: What a person may do with it beyond looking: anything the app offers, by default.
    public init(
        _ media: GalleryItem,
        author: Text? = nil,
        date: Date? = nil,
        caption: Text? = nil,
        access: Access = .open
    ) {
        self.media = media
        self.author = author
        self.date = date
        self.caption = caption
        self.access = access
    }
}
