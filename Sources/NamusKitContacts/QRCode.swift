import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// A QR code for a link or other short text, made with Core Image's generator at error correction level M, so it still
/// reads with about 15% of it hidden or damaged.
///
/// ```swift
/// let image = try QRCode(links.encode(invite)).image(moduleSize: 10)
/// ```
///
/// The image has the four-module light margin scanners need around the code, so it scans on any background. In
/// SwiftUI, show it with `.interpolation(.none)`, so scaling keeps the modules sharp.
public struct QRCode: Sendable, Hashable {
    /// The bytes the code holds: the text's UTF-8.
    public let payload: Data

    /// The width of the light margin around the code, in modules, as the QR code standard asks.
    static let quietZoneModules = 4

    /// The widest image ``image(moduleSize:)`` draws, in pixels: far more than a screen needs, and at most 16 MB of
    /// grey pixels, so even an app extension can afford it.
    static let maximumImageSide = 4_096

    /// Creates a code that holds a link.
    public init(_ url: URL) {
        payload = Data(url.absoluteString.utf8)
    }

    /// Creates a code that holds text.
    public init(_ text: String) {
        payload = Data(text.utf8)
    }

    /// The code drawn in black on white, with its light margin.
    ///
    /// The image is at most 4,096 pixels square: a module size that would make it wider is reduced to the largest
    /// that fits, so a long link can't make an image too large to hold in memory.
    ///
    /// - Parameter moduleSize: The width of each module, the code's smallest square, in pixels: at least 1. 10 by
    ///   default.
    /// - Returns: A grayscale image `(modules + 8) × moduleSize` pixels square.
    /// - Throws: ``ContactsError/tooLongForQRCode`` if the text doesn't fit in a QR code at level M, about 2,300 bytes,
    ///   or ``ContactsError/drawingFailed`` if Core Image or Core Graphics can't draw it, which isn't expected.
    public func image(moduleSize: Int = 10) throws(ContactsError) -> CGImage {
        precondition(moduleSize >= 1, "A QR module must be at least 1 pixel")
        let modules = try Self.modules(of: payload)
        let fittingModuleSize = Self.maximumImageSide / (modules.count + 2 * Self.quietZoneModules)
        return try Self.draw(modules, moduleSize: min(moduleSize, fittingModuleSize))
    }

    /// The code's modules, row by row from the top, true for dark, without the margin.
    static func modules(of payload: Data) throws(ContactsError) -> [[Bool]] {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = payload
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { throw .tooLongForQRCode }
        // The generator draws a module a pixel, with a margin of its own whose width isn't documented, so read the
        // pixels back and find the code: the finder patterns fill three of its corners, so the dark pixels' bounds are
        // the code's own.
        let extent = output.extent.integral
        guard let rendered = CIContext().createCGImage(output, from: extent) else { throw .drawingFailed }
        let width = rendered.width
        let height = rendered.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .none
            context.draw(rendered, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { throw .drawingFailed }
        // A bitmap context's first row in memory is the image's top row.
        let isDark = { (row: Int, column: Int) in pixels[row * width + column] < 128 }
        let darkRows = (0..<height).filter { row in (0..<width).contains { isDark(row, $0) } }
        let darkColumns = (0..<width).filter { column in (0..<height).contains { isDark($0, column) } }
        guard let top = darkRows.first, let bottom = darkRows.last,
              let left = darkColumns.first, let right = darkColumns.last,
              bottom - top == right - left else {
            throw .drawingFailed
        }
        return (top...bottom).map { row in (left...right).map { column in isDark(row, column) } }
    }

    /// `modules` drawn black on white, `moduleSize` pixels each, inside the light margin.
    static func draw(_ modules: [[Bool]], moduleSize: Int) throws(ContactsError) -> CGImage {
        let side = (modules.count + 2 * quietZoneModules) * moduleSize
        var pixels = [UInt8](repeating: 255, count: side * side)
        for (row, dark) in modules.enumerated() {
            for (column, isDark) in dark.enumerated() where isDark {
                let top = (row + quietZoneModules) * moduleSize
                let left = (column + quietZoneModules) * moduleSize
                for line in top..<(top + moduleSize) {
                    let start = line * side + left
                    pixels.replaceSubrange(start..<(start + moduleSize), with: repeatElement(0, count: moduleSize))
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bitsPerPixel: 8,
                  bytesPerRow: side,
                  space: CGColorSpaceCreateDeviceGray(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            throw .drawingFailed
        }
        return image
    }
}
