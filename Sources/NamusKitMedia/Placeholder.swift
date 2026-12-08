import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// A tiny copy of a photo or a video's poster frame, sent with its description, for the receiver to show blurred in
/// the picture's shape while the media itself arrives.
///
/// It's a JPEG of ``maximumDimension`` pixels on its longer side, at most ``maximumByteCount`` bytes, beside the size
/// of the picture it stands for. Make one with ``PhotoProcessor/placeholder(of:)``, or have
/// ``PhotoProcessor/prepare(_:settings:)`` make one; a received one is checked as it's created, so a hostile one can't
/// make the receiver decode anything large.
public struct Placeholder: Sendable, Hashable {
    /// The longer side of a placeholder this kit makes, in pixels.
    public static let maximumDimension = 32
    /// The largest placeholder JPEG accepted, in bytes.
    public static let maximumByteCount = 2048
    /// The longer side a received placeholder may claim: a little over ``maximumDimension``, for other encoders.
    static let maximumDecodedDimension = 64

    /// The tiny JPEG.
    public let jpegData: Data
    /// The size of the picture it stands for, upright: the shape to show it in.
    public let pixelSize: PixelSize

    /// A placeholder of `jpegData` for a picture of `pixelSize`, checked before it's accepted.
    ///
    /// - Throws: ``MediaError/malformedData`` when `jpegData` isn't a JPEG, is larger than ``maximumByteCount``,
    ///   or claims more than 64 pixels on a side, or when `pixelSize` is empty.
    public init(jpegData: Data, pixelSize: PixelSize) throws(MediaError) {
        guard jpegData.count <= Self.maximumByteCount,
              jpegData.starts(with: [0xFF, 0xD8, 0xFF]),
              !pixelSize.isEmpty,
              let size = try? ImageReader(
                  .data(jpegData),
                  limits: DecodingLimits(
                      maximumDimension: Self.maximumDecodedDimension,
                      maximumPixelCount: Self.maximumDecodedDimension * Self.maximumDecodedDimension
                  )
              ).pixelSize,
              !size.isEmpty
        else { throw .malformedData }
        self.jpegData = jpegData
        self.pixelSize = pixelSize
    }

    /// A placeholder made from the image `reader` opened, standing for a picture of `pixelSize`.
    init(reader: ImageReader, pixelSize: PixelSize) throws(MediaError) {
        let small = try reader.image(maximumDimension: Self.maximumDimension)
        // Drawn into plain device RGB over white: no colour profile to carry, and no transparency for JPEG to darken.
        let width = small.width
        let height = small.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw .encodingFailed }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(small, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let flat = context.makeImage() else { throw .encodingFailed }

        var quality = 0.6
        var jpeg = try Self.encode(flat, quality: quality)
        while jpeg.count > Self.maximumByteCount, quality > 0.15 {
            quality -= 0.1
            jpeg = try Self.encode(flat, quality: quality)
        }
        guard jpeg.count <= Self.maximumByteCount else { throw .encodingFailed }
        try self.init(jpegData: jpeg, pixelSize: pixelSize)
    }

    /// `image` as a JPEG at `quality`, without the colour profile an encoder may embed: a few kilobytes that would
    /// outweigh the picture, where a JPEG without one is read as sRGB anyway.
    static func encode(_ image: CGImage, quality: Double) throws(MediaError) -> Data {
        removingColorProfile(from: try ImageWriter.encode(image, as: .jpeg(quality: quality)).data)
    }

    /// `jpeg` without its ICC profile segments; `jpeg` unchanged when its segments can't be followed.
    static func removingColorProfile(from jpeg: Data) -> Data {
        let bytes = [UInt8](jpeg)
        guard bytes.starts(with: [0xFF, 0xD8]) else { return jpeg }
        let profileSignature = Array("ICC_PROFILE\0".utf8)
        var kept = [UInt8](bytes[0..<2])
        var index = 2
        while index + 4 <= bytes.count {
            guard bytes[index] == 0xFF else { return jpeg }
            let marker = bytes[index + 1]
            // From the start of the scan on, the bytes are the picture itself.
            if marker == 0xDA || marker == 0xD9 {
                kept += bytes[index...]
                return Data(kept)
            }
            let length = Int(bytes[index + 2]) << 8 | Int(bytes[index + 3])
            let end = index + 2 + length
            guard length >= 2, end <= bytes.count else { return jpeg }
            let isProfile = marker == 0xE2 && bytes[(index + 4)..<end].starts(with: profileSignature)
            if !isProfile { kept += bytes[index..<end] }
            index = end
        }
        return jpeg
    }

    /// The tiny picture scaled up and blurred by `context`, ready to fill a view of ``pixelSize``'s shape; nil when
    /// it can't be decoded.
    ///
    /// A Core Image context is costly to make and safe to share, so make one for the app, or for a list, and pass it
    /// to every call. Each call decodes and blurs anew, so keep the result while the view shows it.
    ///
    /// ```swift
    /// let context = CIContext(options: [.cacheIntermediates: false])
    /// let image = placeholder.blurredImage(using: context)
    /// ```
    public func blurredImage(using context: CIContext) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(jpegData as CFData, options),
              let small = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let scale = CGAffineTransform(scaleX: Self.blurScale, y: Self.blurScale)
        let scaled = CIImage(cgImage: small).transformed(by: scale)
        let extent = scaled.extent.integral
        let sigma = max(extent.width, extent.height) * Self.blurWidth
        let blurred = scaled.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent)
        return context.createCGImage(blurred, from: extent)
    }

    /// How many times larger the blurred picture is than the placeholder.
    private static let blurScale: CGFloat = 8
    /// The blur's width as a share of the blurred picture's longer side.
    private static let blurWidth: CGFloat = 0.04
}
