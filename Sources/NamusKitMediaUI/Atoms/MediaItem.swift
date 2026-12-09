import Foundation
import NamusKitMedia

/// A photo, video or voice note as the media screens show it: what kind it is, when it's from, its shape, length and
/// size, whether its file is on this device, and whether the person may take it out of the app or see it.
///
/// The app makes one for each piece of media it shows, from what it keeps: most simply from the `MediaDescriptor`
/// NamusKitMedia made of it, with the identifier the app finds it by and the date it was taken or sent.
///
/// ```swift
/// let item = MediaItem(id: attachment.reference, descriptor: descriptor, date: message.date, isOnDevice: hasFile)
/// let picked = MediaItem(id: asset.identifier, kind: .photo, date: asset.creationDate, isOnDevice: true)
/// ```
///
/// Two flags say what the person may do with it, and the screens follow them:
///
/// - An item that doesn't **allow export** is one its sender asked to keep inside the app: it shows, but it can't be
///   saved or shared. Keeping it out of screenshots and screen recordings is the app's to do.
/// - A **concealed** item is one the person may not see yet, such as a photo from someone they haven't accepted. It
///   never downloads and offers nothing but removing it from this device, and NamusKitUI's `concealed(_:label:)` hides
///   it. Keep its file off the device until the person may see it.
///
/// The kit's logs write an item's identifier only redacted, and nothing else about it but its kind.
public struct MediaItem: Sendable, Hashable, Identifiable {
    /// What the app finds the item by, such as an attachment's reference or a library asset's identifier. The kit's
    /// logs write it only redacted.
    public var id: String
    /// What kind of media it is.
    public var kind: MediaKind
    /// When it was taken or sent: what a gallery groups it by.
    public var date: Date
    /// The picture's size, upright, for a photo or video; nil when it isn't known.
    public var pixelSize: PixelSize?
    /// How long it plays, for a video or voice note; nil when it isn't known.
    public var duration: Duration?
    /// How many bytes downloading it takes; nil when it isn't known.
    public var byteCount: Int?
    /// A tiny copy of the picture, to show blurred until the item itself shows; nil when there's none.
    public var placeholder: Placeholder?
    /// Whether its file is on this device: one the person took or sent, or one downloaded already.
    public var isOnDevice: Bool
    /// Whether its file may leave the app, saved or shared; false when its sender asked to keep it inside the app.
    public var allowsExport: Bool
    /// Whether the person may not see it yet, so it never downloads, and offers nothing but removing it.
    public var isConcealed: Bool

    /// Creates an item.
    ///
    /// - Parameters:
    ///   - id: What the app finds the item by.
    ///   - kind: What kind of media it is.
    ///   - date: When it was taken or sent.
    ///   - pixelSize: The picture's size, upright; nil when it isn't known.
    ///   - duration: How long it plays; nil when it isn't known.
    ///   - byteCount: How many bytes downloading it takes; nil when it isn't known.
    ///   - placeholder: A tiny copy to show blurred meanwhile; nil when there's none.
    ///   - isOnDevice: Whether its file is on this device; false by default.
    ///   - allowsExport: Whether its file may be saved or shared; true by default.
    ///   - isConcealed: Whether the person may not see it yet; false by default.
    public init(
        id: String,
        kind: MediaKind,
        date: Date,
        pixelSize: PixelSize? = nil,
        duration: Duration? = nil,
        byteCount: Int? = nil,
        placeholder: Placeholder? = nil,
        isOnDevice: Bool = false,
        allowsExport: Bool = true,
        isConcealed: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.date = date
        self.pixelSize = pixelSize
        self.duration = duration
        self.byteCount = byteCount
        self.placeholder = placeholder
        self.isOnDevice = isOnDevice
        self.allowsExport = allowsExport
        self.isConcealed = isConcealed
    }

    /// Creates an item from the description NamusKitMedia made of its media: its kind, shape, length, size and
    /// placeholder.
    ///
    /// - Parameters:
    ///   - id: What the app finds the item by.
    ///   - descriptor: The description of its media.
    ///   - date: When it was taken or sent.
    ///   - isOnDevice: Whether its file is on this device; false by default, as for media that has just arrived.
    ///   - allowsExport: Whether its file may be saved or shared; true by default.
    ///   - isConcealed: Whether the person may not see it yet; false by default.
    public init(
        id: String,
        descriptor: MediaDescriptor,
        date: Date,
        isOnDevice: Bool = false,
        allowsExport: Bool = true,
        isConcealed: Bool = false
    ) {
        self.init(
            id: id,
            kind: descriptor.kind,
            date: date,
            pixelSize: descriptor.pixelSize,
            duration: descriptor.duration,
            byteCount: descriptor.byteCount,
            placeholder: descriptor.placeholder,
            isOnDevice: isOnDevice,
            allowsExport: allowsExport,
            isConcealed: isConcealed
        )
    }

    /// The picture's width over its height, so a view keeps the room it needs before the picture loads: from its size,
    /// or else its placeholder's; nil when neither is known.
    public var aspectRatio: Double? {
        if let pixelSize, !pixelSize.isEmpty {
            return pixelSize.aspectRatio
        }
        return placeholder.map(\.pixelSize.aspectRatio)
    }
}
