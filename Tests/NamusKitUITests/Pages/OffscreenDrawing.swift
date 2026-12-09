import CoreGraphics
import SwiftUI
@testable import NamusKitUI
#if os(macOS)
import AppKit
#endif

/// Draws a view off screen, at its ideal size, for the tests that look at what the kit's views draw.
///
/// On the Mac it draws through a hosting view's display cache, as AppKit draws a view into an image. SwiftUI's
/// `ImageRenderer` isn't used for pixels there: it drops what sits under `glassEffect(_:in:)`, which every surface
/// applies (as `.identity` where the theme draws no glass, so the view keeps one structure), and after drawing real
/// glass it can hand back an earlier image. A probe drew a red capsule under `.identity` glass 300 times with each:
/// `ImageRenderer` came back transparent every time, the hosting view right every time. Neither draws real glass: the
/// display cache comes out empty wherever there is some, so draw views with Reduce Transparency on, or leave out what
/// glass alone draws.
@MainActor
enum OffscreenDrawing {
    /// `view` drawn at its ideal size, or nil when it has no size or can't be drawn.
    static func image(of view: some View) -> CGImage? {
        #if os(macOS)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard !host.bounds.isEmpty, let cache = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return nil
        }
        host.cacheDisplay(in: host.bounds, to: cache)
        return cache.cgImage
        #else
        let renderer = ImageRenderer(content: view)
        return renderer.cgImage
        #endif
    }
}

/// The pixels of an image in sRGB, eight bits a channel, premultiplied, the top row first.
struct Pixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    /// The pixels of `image`, or nil when it can't be read.
    init?(_ image: CGImage) {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// Whether any pixel is not fully transparent.
    var hasVisiblePixels: Bool {
        stride(from: 3, to: bytes.count, by: 4).contains { bytes[$0] > 0 }
    }

    /// The colour and opacity of the pixel in `column` and `row`.
    func colour(column: Int, row: Int) -> (colour: SRGBColor, alpha: UInt8) {
        let index = (row * width + column) * 4
        return (SRGBColor(red: bytes[index], green: bytes[index + 1], blue: bytes[index + 2]), bytes[index + 3])
    }

    /// How many opaque pixels in `columns` are `colour`, within colour management's rounding.
    func count(of colour: SRGBColor, inColumns columns: Range<Int>) -> Int {
        (0..<height).reduce(0) { total, row in
            total + columns.filter { column in
                let pixel = self.colour(column: column, row: row)
                return pixel.alpha == 255 && pixel.colour.isClose(to: colour)
            }.count
        }
    }

    /// The middle of the columns where opaque pixels are `colour`, within colour management's rounding; nil where none
    /// is.
    func centreColumn(of colour: SRGBColor) -> Double? {
        let columns = (0..<width).filter { column in
            (0..<height).contains { row in
                let pixel = self.colour(column: column, row: row)
                return pixel.alpha == 255 && pixel.colour.isClose(to: colour)
            }
        }
        guard let first = columns.first, let last = columns.last else { return nil }
        return Double(first + last) / 2
    }

    /// The rows, top first, with a pixel that is not fully transparent.
    var visibleRows: [Int] {
        (0..<height).filter { row in
            (0..<width).contains { column in colour(column: column, row: row).alpha > 0 }
        }
    }

    /// Whether any pixel inside `frame` is not fully transparent.
    func isVisible(inside frame: PixelFrame) -> Bool {
        frame.rows.contains { row in
            frame.columns.contains { column in colour(column: column, row: row).alpha > 0 }
        }
    }

    /// Whether any pixel outside `frame` is not fully transparent.
    func isVisible(outside frame: PixelFrame) -> Bool {
        (0..<height).contains { row in
            (0..<width).contains { column in
                !(frame.rows.contains(row) && frame.columns.contains(column))
                    && colour(column: column, row: row).alpha > 0
            }
        }
    }

    /// Whether any pixel in the rows just above and just below `frame`, across its middle half, is not fully
    /// transparent: where a shadow shows, and nothing else a surface draws reaches.
    func isVisible(justOutside frame: PixelFrame) -> Bool {
        let columns = (frame.left + frame.width / 4)..<(frame.left + frame.width * 3 / 4)
        return [frame.top - 1, frame.top + frame.height].contains { row in
            columns.contains { column in colour(column: column, row: row).alpha > 0 }
        }
    }
}

/// A rectangle of whole pixels, or of whole points before it's scaled.
struct PixelFrame {
    var left: Int
    var top: Int
    var width: Int
    var height: Int

    /// The columns it covers.
    var columns: Range<Int> {
        left..<left + width
    }

    /// The rows it covers.
    var rows: Range<Int> {
        top..<top + height
    }

    /// The middle pixel.
    var centre: (column: Int, row: Int) {
        (left + width / 2, top + height / 2)
    }

    /// This frame, given in points, in the pixels of an image drawn at `scale` pixels a point.
    func scaled(by scale: Int) -> PixelFrame {
        PixelFrame(left: left * scale, top: top * scale, width: width * scale, height: height * scale)
    }
}

extension SRGBColor {
    /// Whether each channel is within `tolerance` of `other`'s, as colour management may round a channel or two.
    func isClose(to other: SRGBColor, tolerance: Int = 3) -> Bool {
        abs(Int(red) - Int(other.red)) <= tolerance
            && abs(Int(green) - Int(other.green)) <= tolerance
            && abs(Int(blue) - Int(other.blue)) <= tolerance
    }
}
