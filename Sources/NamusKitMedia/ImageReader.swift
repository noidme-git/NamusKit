import CoreGraphics
import Foundation
import ImageIO

/// One image's file opened for reading: its header checked against the decoding limits, and pixels decoded only as
/// each copy asks for them, downscaled as they're read.
struct ImageReader {
    private let source: CGImageSource
    private let index: Int
    /// The picture's size upright, as its header claims it.
    let pixelSize: PixelSize

    /// Opens `media`, refusing it before any pixel is decoded if its header claims a size past `limits`.
    ///
    /// - Throws: ``MediaError/unreadable`` when it isn't an image ImageIO reads, and
    ///   ``MediaError/exceedsDecodingLimits`` when its size is past the limits.
    init(_ media: ImageSource, limits: DecodingLimits) throws(MediaError) {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let created: CGImageSource? = switch media {
        case .data(let data): CGImageSourceCreateWithData(data as CFData, options)
        case .file(let url): CGImageSourceCreateWithURL(url as CFURL, options)
        }
        guard let created, CGImageSourceGetCount(created) > 0 else { throw .unreadable }
        source = created
        index = CGImageSourceGetPrimaryImageIndex(created)
        guard let size = Self.uprightSize(of: created, at: index) else { throw .unreadable }
        guard limits.allows(size) else { throw .exceedsDecodingLimits }
        pixelSize = size
    }

    /// The image's metadata as its file holds it.
    var properties: [CFString: Any] {
        (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]) ?? [:]
    }

    /// The picture upright, downscaled so its longer side is at most `maximumDimension`; never upscaled.
    ///
    /// - Throws: ``MediaError/unreadable`` when its pixels can't be decoded.
    func image(maximumDimension: Int) throws(MediaError) -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, min(maximumDimension, pixelSize.longerSide))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw .unreadable
        }
        return image
    }

    /// The size the image at `index` of `source` claims, turned when its orientation says it's on its side.
    private static func uprightSize(of source: CGImageSource, at index: Int) -> PixelSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        // Orientations 5 to 8 turn the picture a quarter, so its sides swap.
        return (5...8).contains(orientation)
            ? PixelSize(width: height, height: width)
            : PixelSize(width: width, height: height)
    }
}

/// Writes still images as JPEG or HEIC.
enum ImageWriter {
    /// `image` written as `encoding`, with `properties` as its metadata.
    ///
    /// - Throws: ``MediaError/unsupportedFormat`` when this system can't write the format, and
    ///   ``MediaError/encodingFailed`` when writing fails.
    static func encode(
        _ image: CGImage,
        as encoding: ImageEncoding,
        properties: [CFString: Any] = [:]
    ) throws(MediaError) -> EncodedImage {
        let type = encoding.format.contentType.identifier as CFString
        let writable = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        guard writable.contains(type as String) else { throw .unsupportedFormat }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else {
            throw .unsupportedFormat
        }
        var options = properties
        options[kCGImageDestinationLossyCompressionQuality] = encoding.quality
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw .encodingFailed }
        return EncodedImage(
            data: data as Data,
            format: encoding.format,
            pixelSize: PixelSize(width: image.width, height: image.height)
        )
    }

    /// The metadata from `properties` that `policy` keeps, written for an upright picture.
    ///
    /// Sizes, colour model and orientation are left for the encoder to write from the picture itself.
    static func metadata(from properties: [CFString: Any], keeping policy: MetadataPolicy) -> [CFString: Any] {
        guard policy != .removeAll else { return [:] }
        var kept: [CFString: Any] = [:]
        for key in [
            kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary,
            kCGImagePropertyGPSDictionary, kCGImagePropertyMakerAppleDictionary, kCGImagePropertyExifAuxDictionary
        ] {
            if let value = properties[key] { kept[key] = value }
        }
        // The picture is drawn upright, and an Exif size would describe the original's.
        if var exif = kept[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = nil
            exif[kCGImagePropertyExifPixelYDimension] = nil
            if policy == .removeLocation {
                // A time-zone offset narrows down where the photo was taken.
                exif[kCGImagePropertyExifOffsetTime] = nil
                exif[kCGImagePropertyExifOffsetTimeOriginal] = nil
                exif[kCGImagePropertyExifOffsetTimeDigitized] = nil
            }
            kept[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = kept[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            kept[kCGImagePropertyTIFFDictionary] = tiff
        }
        kept[kCGImagePropertyOrientation] = 1
        if policy == .removeLocation {
            kept[kCGImagePropertyGPSDictionary] = nil
            // IPTC has many ways to name a place, so only the fields known to name none are kept.
            if let iptc = kept[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                kept[kCGImagePropertyIPTCDictionary] = iptc.filter { placeFreeIPTCKeys.contains($0.key as String) }
            }
        }
        return kept
    }

    /// The IPTC fields that say nothing about where a photo was taken or where anyone in it can be found: what it
    /// shows, who made it, when, and the rights to it. Place names, location codes, contact addresses and IPTC
    /// Extension structures aren't among them.
    private static let placeFreeIPTCKeys = Set([
        kCGImagePropertyIPTCObjectName,
        kCGImagePropertyIPTCHeadline,
        kCGImagePropertyIPTCCaptionAbstract,
        kCGImagePropertyIPTCKeywords,
        kCGImagePropertyIPTCCategory,
        kCGImagePropertyIPTCSupplementalCategory,
        kCGImagePropertyIPTCSpecialInstructions,
        kCGImagePropertyIPTCUrgency,
        kCGImagePropertyIPTCStarRating,
        kCGImagePropertyIPTCDateCreated,
        kCGImagePropertyIPTCTimeCreated,
        kCGImagePropertyIPTCDigitalCreationDate,
        kCGImagePropertyIPTCDigitalCreationTime,
        kCGImagePropertyIPTCOriginatingProgram,
        kCGImagePropertyIPTCProgramVersion,
        kCGImagePropertyIPTCByline,
        kCGImagePropertyIPTCBylineTitle,
        kCGImagePropertyIPTCWriterEditor,
        kCGImagePropertyIPTCCredit,
        kCGImagePropertyIPTCSource,
        kCGImagePropertyIPTCCopyrightNotice,
        kCGImagePropertyIPTCRightsUsageTerms,
        kCGImagePropertyIPTCLanguageIdentifier
    ].map { $0 as String })
}
