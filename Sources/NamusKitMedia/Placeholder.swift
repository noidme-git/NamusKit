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
    /// - Throws: ``MediaError/invalidEncoding`` when `jpegData` isn't a JPEG, is larger than ``maximumByteCount``,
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
        else { throw .invalidEncoding }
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
        var encoded = try ImageWriter.encode(flat, as: .jpeg(quality: quality))
        while encoded.data.count > Self.maximumByteCount, quality > 0.15 {
            quality -= 0.1
            encoded = try ImageWriter.encode(flat, as: .jpeg(quality: quality))
        }
        try self.init(jpegData: encoded.data, pixelSize: pixelSize)
    }

    /// The tiny picture scaled up and blurred, ready to fill a view of ``pixelSize``'s shape; nil when it can't be
    /// decoded.
    ///
    /// Each call decodes and blurs anew, so keep the result while the view shows it.
    public func blurredImage() -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(jpegData as CFData, options),
              let small = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let scale = CGAffineTransform(scaleX: Self.blurScale, y: Self.blurScale)
        let scaled = CIImage(cgImage: small).transformed(by: scale)
        let extent = scaled.extent.integral
        let sigma = max(extent.width, extent.height) * Self.blurWidth
        let blurred = scaled.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent)
        return CIContext(options: [.cacheIntermediates: false]).createCGImage(blurred, from: extent)
    }

    /// How many times larger the blurred picture is than the placeholder.
    private static let blurScale: CGFloat = 8
    /// The blur's width as a share of the blurred picture's longer side.
    private static let blurWidth: CGFloat = 0.04
}
