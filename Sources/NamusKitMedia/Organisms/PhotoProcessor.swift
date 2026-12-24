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

    /// A processor that decodes images within `limits`, writing what it does to `log` under "media.photos", with
    /// sizes and byte counts but never a file's name or a pixel.
    public init(limits: DecodingLimits = .standard, log: Log = .disabled) {
        self.limits = limits
        var log = log
        log.category = "media.photos"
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
        log.info("""
            Preparing a photo from \(public: source.logName) as \(public: settings.encoding.format.logName), at most \
            \(settings.maximumDimension) pixels
            """)
        do throws(MediaError) {
            let photo = try encode(source, settings: settings)
            log.info("""
                Prepared a photo of \(public: photo.image.pixelSize), \(photo.image.data.count) bytes, with a \
                thumbnail \(photo.thumbnail != nil) and a placeholder \(photo.placeholder != nil)
                """)
            return photo
        } catch {
            log.write("Couldn't prepare a photo: \(error)", at: error.logLevel)
            throw error
        }
    }

    /// The photo in `source` prepared as `settings` say, logging each step down a byte limit takes.
    private func encode(_ source: ImageSource, settings: PhotoSettings) throws(MediaError) -> PreparedPhoto {
        let reader = try ImageReader(source, limits: limits)
        log.debug("Read a photo of \(public: reader.pixelSize)")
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
                    log.debug("""
                        \(image.data.count) bytes is over \(maximumByteCount): lowering the quality to \
                        \(Self.percent(encoding.quality))%
                        """)
                } else {
                    dimension = dimension * 3 / 4
                    guard dimension >= Self.smallestDimension else {
                        log.debug("Still over \(maximumByteCount) bytes at the smallest size: giving up")
                        throw .exceedsByteLimit
                    }
                    log.debug("\(image.data.count) bytes is over \(maximumByteCount): shrinking to \(dimension) pixels")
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
        log.debug("Encoded the photo at \(Self.percent(encoding.quality))% quality")
        return PreparedPhoto(
            image: image, thumbnail: thumbnail, placeholder: placeholder, metadata: settings.metadata
        )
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
        do throws(MediaError) {
            let reader = try ImageReader(source, limits: limits)
            try MediaError.checkCancellation()
            let thumbnail = try ImageWriter.encode(reader.image(maximumDimension: maximumDimension), as: encoding)
            log.debug("Made a thumbnail of \(public: thumbnail.pixelSize), \(thumbnail.data.count) bytes")
            return thumbnail
        } catch {
            log.write("Couldn't make a thumbnail: \(error)", at: error.logLevel)
            throw error
        }
    }

    /// A tiny copy of the photo in `source`, for a receiver to show blurred while the photo itself arrives.
    ///
    /// For a video, pass its poster frame (``VideoTranscoder/posterFrame(of:at:maximumDimension:encoding:)``).
    ///
    /// - Throws: ``MediaError/unreadable``, ``MediaError/exceedsDecodingLimits`` or ``MediaError/cancelled``.
    @concurrent
    public func placeholder(of source: ImageSource) async throws(MediaError) -> Placeholder {
        do throws(MediaError) {
            let reader = try ImageReader(source, limits: limits)
            try MediaError.checkCancellation()
            let placeholder = try Placeholder(reader: reader, pixelSize: reader.pixelSize)
            log.debug("Made a placeholder for a photo of \(public: reader.pixelSize)")
            return placeholder
        } catch {
            log.write("Couldn't make a placeholder: \(error)", at: error.logLevel)
            throw error
        }
    }

    /// The upright size the photo in `source` claims, read from its header without decoding a pixel.
    ///
    /// Use it to lay out a received photo before it's decoded, or to refuse one too large to show.
    ///
    /// - Throws: ``MediaError/unreadable`` when `source` isn't an image, and ``MediaError/exceedsDecodingLimits``
    ///   when it's past the ``limits``.
    public func pixelSize(of source: ImageSource) throws(MediaError) -> PixelSize {
        do throws(MediaError) {
            let size = try ImageReader(source, limits: limits).pixelSize
            log.debug("Read the size of a photo: \(public: size)")
            return size
        } catch {
            log.write("Couldn't read the size of a photo: \(error)", at: error.logLevel)
            throw error
        }
    }

    /// The lowest quality a byte limit steps down to before the photo shrinks instead.
    static let lowestQuality = 0.3
    /// The smallest a byte limit shrinks a photo to before giving up.
    static let smallestDimension = 64
    /// The quality thumbnails are written at.
    static let thumbnailQuality = 0.7

    /// A quality as a whole percentage, for logs: 0.7 as 70, whatever the sums that reached it left over.
    static func percent(_ quality: Double) -> Int {
        Int((quality * 100).rounded())
    }
}
