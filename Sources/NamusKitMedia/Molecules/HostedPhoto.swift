import Foundation

/// Where a ``PhotoHost`` keeps a published photo and its thumbnail, and what anyone fetching them should get.
///
/// The addresses are public: anyone given them can fetch the photo. Keep them out of logs all the same, as they say
/// which photo someone published.
public struct HostedPhoto: Sendable, Hashable {
    /// Where the photo can be fetched.
    public var url: URL
    /// Where its thumbnail can be fetched, or nil when it was published without one.
    public var thumbnailURL: URL?
    /// The SHA-256 of the photo's bytes, for whoever fetches it to check them.
    public var contentHash: ContentHash
    /// The SHA-256 of the thumbnail's bytes, or nil when it was published without one.
    public var thumbnailHash: ContentHash?
    /// The photo's size, so it can be laid out before it's fetched.
    public var pixelSize: PixelSize
    /// The photo's MIME type, such as "image/jpeg".
    public var mimeType: String
    /// The photo's length, in bytes.
    public var byteCount: Int

    /// A photo kept at `url`, with the hash, size, type and length of its bytes, and its thumbnail's address and hash
    /// when it has one.
    public init(
        url: URL,
        thumbnailURL: URL? = nil,
        contentHash: ContentHash,
        thumbnailHash: ContentHash? = nil,
        pixelSize: PixelSize,
        mimeType: String,
        byteCount: Int
    ) {
        self.url = url
        self.thumbnailURL = thumbnailURL
        self.contentHash = contentHash
        self.thumbnailHash = thumbnailHash
        self.pixelSize = pixelSize
        self.mimeType = mimeType
        self.byteCount = byteCount
    }
}
