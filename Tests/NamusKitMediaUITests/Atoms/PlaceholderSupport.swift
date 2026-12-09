import CoreGraphics
import Foundation
import ImageIO
import NamusKitMedia
import Testing
import UniformTypeIdentifiers

/// A real placeholder: a tiny JPEG of one colour, standing for a picture of `size`.
func makePlaceholder(for size: PixelSize) throws -> Placeholder {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
        data: nil,
        width: 8,
        height: 6,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    context.setFillColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.5] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return try Placeholder(jpegData: data as Data, pixelSize: size)
}
