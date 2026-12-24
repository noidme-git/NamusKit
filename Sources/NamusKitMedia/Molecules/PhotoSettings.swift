/// How ``PhotoProcessor`` prepares a photo for sending: how large, in what format, how small a file, which metadata,
/// and which smaller copies to make beside it.
public struct PhotoSettings: Sendable, Hashable {
    /// The longest side of the prepared photo, in pixels. A smaller photo keeps its size.
    ///
    /// - Precondition: Larger than zero.
    public var maximumDimension: Int {
        didSet { Self.checkDimension(maximumDimension) }
    }
    /// The format and quality it's written in.
    public var encoding: ImageEncoding
    /// The largest file allowed, in bytes, or nil for no limit. When the photo comes out larger, the quality steps
    /// down to 0.3, then the photo shrinks by a quarter at a time, until it fits.
    ///
    /// - Precondition: Larger than zero when given.
    public var maximumByteCount: Int? {
        didSet { Self.checkByteCount(maximumByteCount) }
    }
    /// Which metadata the prepared photo keeps. None by default.
    public var metadata: MetadataPolicy
    /// The longest side of a thumbnail made beside it, or nil for none.
    ///
    /// - Precondition: Larger than zero when given.
    public var thumbnailDimension: Int? {
        didSet { Self.checkThumbnailDimension(thumbnailDimension) }
    }
    /// Whether to make a ``Placeholder`` beside it, for the receiver to show while the photo arrives.
    public var includesPlaceholder: Bool

    /// Creates settings. The defaults are those of ``standard``.
    ///
    /// - Precondition: `maximumDimension`, and `maximumByteCount` and `thumbnailDimension` when given, are larger
    ///   than zero.
    public init(
        maximumDimension: Int = 2048,
        encoding: ImageEncoding = .jpeg(quality: 0.8),
        maximumByteCount: Int? = nil,
        metadata: MetadataPolicy = .removeAll,
        thumbnailDimension: Int? = 320,
        includesPlaceholder: Bool = true
    ) {
        Self.checkDimension(maximumDimension)
        Self.checkByteCount(maximumByteCount)
        Self.checkThumbnailDimension(thumbnailDimension)
        self.maximumDimension = maximumDimension
        self.encoding = encoding
        self.maximumByteCount = maximumByteCount
        self.metadata = metadata
        self.thumbnailDimension = thumbnailDimension
        self.includesPlaceholder = includesPlaceholder
    }

    // The settings' rules, checked as they're created and whenever one is changed.

    private static func checkDimension(_ dimension: Int) {
        precondition(dimension > 0, "A photo's maximum dimension must be larger than zero")
    }

    private static func checkByteCount(_ byteCount: Int?) {
        precondition(byteCount.map { $0 > 0 } ?? true, "A maximum byte count must be larger than zero")
    }

    private static func checkThumbnailDimension(_ dimension: Int?) {
        precondition(dimension.map { $0 > 0 } ?? true, "A thumbnail dimension must be larger than zero")
    }

    /// 2,048 pixels on the longer side as JPEG at 0.8, no metadata, a 320-pixel thumbnail and a placeholder: sharp on
    /// any phone's screen, a few hundred kilobytes.
    public static let standard = PhotoSettings()

    /// 1,280 pixels on the longer side as JPEG at 0.7, 200 KB at most, no metadata, a 240-pixel thumbnail and a
    /// placeholder: for slow or metered networks.
    public static let compact = PhotoSettings(
        maximumDimension: 1280,
        encoding: .jpeg(quality: 0.7),
        maximumByteCount: 200_000,
        thumbnailDimension: 240
    )
}

/// A photo ready to send: the photo itself, the smaller copies its settings asked for, and which metadata it kept.
///
/// An app gets one only from ``PhotoProcessor``, so a prepared photo is always upright, downscaled and re-encoded,
/// and its ``metadata`` says truly what it kept. A ``PhotoHost`` publishes only one that kept none.
public struct PreparedPhoto: Sendable, Hashable {
    /// The photo: upright, downscaled, re-encoded, with only the metadata its settings keep.
    public internal(set) var image: EncodedImage
    /// A small copy for lists and previews, without metadata; nil when the settings asked for none.
    public internal(set) var thumbnail: EncodedImage?
    /// A tiny copy for the receiver to show blurred while the photo arrives; nil when the settings asked for none.
    public internal(set) var placeholder: Placeholder?
    /// Which metadata ``image`` kept: the ``PhotoSettings/metadata`` it was prepared with. The thumbnail and the
    /// placeholder keep none, whatever it says.
    public internal(set) var metadata: MetadataPolicy

    /// A prepared photo of `image`, which kept the metadata `metadata` says, with its `thumbnail` and `placeholder`.
    package init(
        image: EncodedImage,
        thumbnail: EncodedImage? = nil,
        placeholder: Placeholder? = nil,
        metadata: MetadataPolicy
    ) {
        self.image = image
        self.thumbnail = thumbnail
        self.placeholder = placeholder
        self.metadata = metadata
    }
}
