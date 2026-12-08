import CoreGraphics
import Foundation
import NamusKitCore

/// Prepares photos for sending, and makes thumbnails and placeholders of photos sent or received.
///
/// A photo is decoded once, at no more than the size each copy needs, and only after its header passes the
/// ``DecodingLimits``, so a photo from anyone can be passed in. Copies come out upright, with the metadata their
/// settings keep: none unless asked.
///
/// ```swift
/// let processor = PhotoProcessor(log: log)
/// let photo = try await processor.prepare(.file(pickedURL), settings: .standard)
/// upload(photo.image.data)
/// ```
///
/// The work runs off the caller's actor, so calling from the main actor keeps the interface responsive.
public struct PhotoProcessor: Sendable {
    /// The largest image this processor decodes.
    public let limits: DecodingLimits
    private let log: Log

    /// A processor that decodes images within `limits`, writing what it does to `log`.
    public init(limits: DecodingLimits = .standard, log: Log = .disabled) {
        self.limits = limits
        var log = log
        log.category = "media"
        self.log = log
    }

    /// The photo in `source` prepared for sending: downscaled, re-encoded and stripped as `settings` say, with a
    /// thumbnail and a placeholder when they ask for them.
    ///
    /// - Throws: ``MediaError/unreadable`` when `source` isn't an image, ``MediaError/exceedsDecodingLimits`` when
    ///   it's past the ``limits``, ``MediaError/unsupportedFormat`` when this system can't write the format,
    ///   ``MediaError/exceedsByteLimit`` when it can't be made small enough, and ``MediaError/cancelled``.
    @concurrent
    public func prepare(
        _ source: ImageSource,
        settings: PhotoSettings = .standard
    ) async throws(MediaError) -> PreparedPhoto {
        let reader = try ImageReader(source, limits: limits)
        let metadata = ImageWriter.metadata(from: reader.properties, keeping: settings.metadata)
        var dimension = min(settings.maximumDimension, reader.pixelSize.longerSide)
        var encoding = settings.encoding
        try MediaError.checkCancellation()
        // Decoded once for each size; a lower quality only encodes the same pixels again.
        var decoded = try reader.image(maximumDimension: dimension)
        var image = try ImageWriter.encode(decoded, as: encoding, properties: metadata)

        if let maximumByteCount = settings.maximumByteCount {
            while image.data.count > maximumByteCount {
                try MediaError.checkCancellation()
                if encoding.quality > Self.lowestQuality + 0.001 {
                    encoding.quality = max(Self.lowestQuality, encoding.quality - 0.1)
                } else {
                    dimension = dimension * 3 / 4
                    guard dimension >= Self.smallestDimension else {
                        log.warning("A photo couldn't be made smaller than \(maximumByteCount) bytes")
                        throw .exceedsByteLimit
                    }
                    decoded = try reader.image(maximumDimension: dimension)
                }
                image = try ImageWriter.encode(decoded, as: encoding, properties: metadata)
            }
        }

        var thumbnail: EncodedImage?
        if let thumbnailDimension = settings.thumbnailDimension {
            try MediaError.checkCancellation()
            let small = try reader.image(maximumDimension: min(thumbnailDimension, dimension))
            let thumbnailEncoding = ImageEncoding(format: encoding.format, quality: Self.thumbnailQuality)
            thumbnail = try ImageWriter.encode(small, as: thumbnailEncoding)
        }
        var placeholder: Placeholder?
        if settings.includesPlaceholder {
            try MediaError.checkCancellation()
            placeholder = try Placeholder(reader: reader, pixelSize: image.pixelSize)
        }
        log.debug("Prepared a photo of \(image.data.count) bytes at quality \(encoding.quality)")
        return PreparedPhoto(image: image, thumbnail: thumbnail, placeholder: placeholder)
    }

    /// A small copy of the photo in `source`, upright and without metadata, for lists and previews.
    ///
    /// - Throws: ``MediaError/unreadable``, ``MediaError/exceedsDecodingLimits``, ``MediaError/unsupportedFormat`` or
    ///   ``MediaError/cancelled``.
    /// - Precondition: `maximumDimension` is larger than zero.
    @concurrent
    public func thumbnail(
        of source: ImageSource,
        maximumDimension: Int = 320,
        encoding: ImageEncoding = .jpeg(quality: 0.7)
    ) async throws(MediaError) -> EncodedImage {
        precondition(maximumDimension > 0, "A thumbnail's maximum dimension must be larger than zero")
        let reader = try ImageReader(source, limits: limits)
        try MediaError.checkCancellation()
        return try ImageWriter.encode(reader.image(maximumDimension: maximumDimension), as: encoding)
    }

    /// A tiny copy of the photo in `source`, for a receiver to show blurred while the photo itself arrives.
    ///
    /// For a video, pass its poster frame (``VideoTranscoder/posterFrame(of:at:maximumDimension:encoding:)``).
    ///
    /// - Throws: ``MediaError/unreadable``, ``MediaError/exceedsDecodingLimits`` or ``MediaError/cancelled``.
    @concurrent
    public func placeholder(of source: ImageSource) async throws(MediaError) -> Placeholder {
        let reader = try ImageReader(source, limits: limits)
        try MediaError.checkCancellation()
        return try Placeholder(reader: reader, pixelSize: reader.pixelSize)
    }

    /// The upright size the photo in `source` claims, read from its header without decoding a pixel.
    ///
    /// Use it to lay out a received photo before it's decoded, or to refuse one too large to show.
    ///
    /// - Throws: ``MediaError/unreadable`` when `source` isn't an image, and ``MediaError/exceedsDecodingLimits``
    ///   when it's past the ``limits``.
    public func pixelSize(of source: ImageSource) throws(MediaError) -> PixelSize {
        try ImageReader(source, limits: limits).pixelSize
    }

    /// The lowest quality a byte limit steps down to before the photo shrinks instead.
    static let lowestQuality = 0.3
    /// The smallest a byte limit shrinks a photo to before giving up.
    static let smallestDimension = 64
    /// The quality thumbnails are written at.
    static let thumbnailQuality = 0.7
}
