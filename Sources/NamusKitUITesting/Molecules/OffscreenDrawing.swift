import CoreGraphics
import SwiftUI
import NamusKitUI
#if os(macOS)
import AppKit
#else
import UIKit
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
///
/// The bitmap AppKit makes for a display cache is in Generic RGB, which can't hold sRGB's most saturated colours: pure
/// red came back as (255, 37, 0) and the solid family's danger red, #CF001D, as #CF1D1D. So the cache is tagged sRGB
/// before the view is drawn into it, and every colour comes back as the kit drew it.
///
/// On iOS it draws a ``HostedView``, a hosting controller in a window off screen, into an sRGB bitmap. There
/// `ImageRenderer` drops what sits under glass too, and stops the test process at a part the system draws for SwiftUI,
/// such as a navigation stack; `drawHierarchy(in:afterScreenUpdates:)` gets nothing back from the render server in a
/// test process with no app.
@MainActor
package enum OffscreenDrawing {
    /// `view` drawn at its ideal size, or nil when it has no size or can't be drawn.
    ///
    /// It's drawn at `scale` pixels to the point, as a Retina display draws at 2, or at the display's own scale when
    /// `scale` is nil. The view is laid out in its ideal size rounded up to whole points, so it never has less room
    /// than it asks for: on the Mac where a scale is given, and the Mac draws that size; on iOS always. Text on iOS
    /// makes a view's ideal size a fraction of a point, so iOS lays the view out on the drawing's pixels from the
    /// top-leading corner, and draws its ideal size to the nearest pixel (``HostedView/image()``). A view that changes
    /// its size as it's laid out is drawn at the size it settles at.
    package static func image(of view: some View, scale: Int? = nil) -> CGImage? {
        #if os(macOS)
        let host = NSHostingView(rootView: view)
        IdealLayout.laidOut(rounded: scale != nil) {
            host.fittingSize
        } layOut: { room in
            host.frame = CGRect(origin: .zero, size: room)
            host.layoutSubtreeIfNeeded()
        }
        return image(of: host, scale: scale)
        #else
        return HostedView(view, scale: scale).image()
        #endif
    }

    #if os(macOS)
    /// `view` drawn at its ideal size, at `scale` pixels to the point, once it has settled in a window off screen, as a
    /// ``WindowedView`` settles one.
    ///
    /// A scroll view scrolls only in a window, once the run loop has turned: drawn by ``image(of:scale:)``, it shows
    /// its top, wherever it was asked to scroll. Settled first, it shows where it scrolled to, such as its default
    /// anchor's end, or a row it scrolls to as it appears.
    package static func settledImage(of view: some View, scale: Int) -> CGImage? {
        let host = NSHostingView(rootView: view)
        let windowed = WindowedView(host: host, size: IdealLayout.wholePoints(host.fittingSize))
        defer { windowed.close() }
        return image(of: host, scale: scale)
    }

    /// `host` as it draws now, or nil when it has no size or can't be drawn.
    private static func image(of host: NSView, scale: Int?) -> CGImage? {
        guard !host.bounds.isEmpty, let cache = cache(for: host, scale: scale)?.retagging(with: .sRGB) else {
            return nil
        }
        cache.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: cache)
        return cache.cgImage
    }

    /// A bitmap to draw `host` into: the one AppKit makes for its display, or one with `scale` pixels to the point.
    private static func cache(for host: NSView, scale: Int?) -> NSBitmapImageRep? {
        guard let scale else {
            return host.bitmapImageRepForCachingDisplay(in: host.bounds)
        }
        return NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(host.bounds.width) * scale,
            pixelsHigh: Int(host.bounds.height) * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
    }
    #endif

    /// Whether text drawn here grows with the text size. iOS draws Dynamic Type; the Mac draws every text size the
    /// same, so there a test that a view keeps or changes its size with the text proves nothing.
    package static var textGrowsWithTextSize: Bool {
        func width(_ textSize: DynamicTypeSize) -> Int? {
            image(of: Text(verbatim: "Aa").font(.body).environment(\.dynamicTypeSize, textSize))?.width
        }
        return (width(.accessibility5) ?? 0) > (width(.large) ?? 0)
    }

    /// How large body text is drawn here at `textSize`, as a multiple of its size at the default text size: its point
    /// size over its default one, about three times at the largest on iOS, which draws Dynamic Type; one at every size
    /// on the Mac, which doesn't. A test holds what grows with the type, such as how far a script's ink reaches past
    /// its frame, to that much more. A layout metric's scale grows more slowly: 2.8 times at the largest size, for
    /// type drawn 3.1 times as large.
    package nonisolated static func textScale(at textSize: DynamicTypeSize) -> CGFloat {
        #if os(macOS)
        return 1
        #else
        func pointSize(_ size: DynamicTypeSize) -> CGFloat {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            return UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        }
        return pointSize(textSize) / pointSize(.large)
        #endif
    }
}

/// The pixels of an image in sRGB, eight bits a channel, the top row first; equal where every pixel is.
package struct Pixels: Equatable {
    package let width: Int
    package let height: Int
    private let bytes: [UInt8]

    /// The pixels of `image`, or nil when it can't be read.
    package init?(_ image: CGImage) {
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
    package var hasVisiblePixels: Bool {
        stride(from: 3, to: bytes.count, by: 4).contains { bytes[$0] > 0 }
    }

    /// The colour and opacity of the pixel in `column` and `row`: the colour as drawn, before its opacity is applied
    /// (exact where it's opaque, and within a step or two of rounding where it's at least half covered).
    package func colour(column: Int, row: Int) -> (colour: SRGBColor, alpha: UInt8) {
        let index = (row * width + column) * 4
        let alpha = bytes[index + 3]
        func unpremultiplied(_ channel: UInt8) -> UInt8 {
            guard alpha > 0 else { return 0 }
            return UInt8(min((Int(channel) * 255 + Int(alpha) / 2) / Int(alpha), 255))
        }
        let colour = SRGBColor(
            red: unpremultiplied(bytes[index]),
            green: unpremultiplied(bytes[index + 1]),
            blue: unpremultiplied(bytes[index + 2])
        )
        return (colour, alpha)
    }

    /// Whether the pixel in `column` and `row` shows `colour`: it's at least half covered, and in that colour within
    /// colour management's rounding. Type and thin symbols count by the pixels inside their strokes, which AppKit draws
    /// at a fraction of a pixel, so few or none of them are wholly covered; the pixels at an edge, where a colour is
    /// drawn over another, are a mix of the two and show neither.
    package func shows(_ colour: SRGBColor, column: Int, row: Int) -> Bool {
        let pixel = self.colour(column: column, row: row)
        return pixel.alpha >= 128 && pixel.colour.isClose(to: colour)
    }

    /// How many pixels in `columns` show `colour`.
    package func count(of colour: SRGBColor, inColumns columns: Range<Int>) -> Int {
        (0..<height).reduce(0) { total, row in
            total + columns.filter { column in shows(colour, column: column, row: row) }.count
        }
    }

    /// The middle of the columns with pixels that show `colour`; nil where none does.
    package func centreColumn(of colour: SRGBColor) -> Double? {
        let columns = (0..<width).filter { column in
            (0..<height).contains { row in shows(colour, column: column, row: row) }
        }
        guard let first = columns.first, let last = columns.last else { return nil }
        return Double(first + last) / 2
    }

    /// The rows, top first, with a pixel that shows `colour`.
    package func rows(showing colour: SRGBColor) -> [Int] {
        (0..<height).filter { row in
            (0..<width).contains { column in shows(colour, column: column, row: row) }
        }
    }

    /// The rows, top first, with a pixel that is not fully transparent.
    package var visibleRows: [Int] {
        (0..<height).filter { row in
            (0..<width).contains { column in colour(column: column, row: row).alpha > 0 }
        }
    }

    /// Whether any pixel inside `frame` is not fully transparent.
    package func isVisible(inside frame: PixelFrame) -> Bool {
        frame.rows.contains { row in
            frame.columns.contains { column in colour(column: column, row: row).alpha > 0 }
        }
    }

    /// How much is drawn inside `frame`: the sum of its pixels' opacity, so a heavier or larger mark has more.
    package func ink(inside frame: PixelFrame) -> Int {
        frame.rows.reduce(0) { sum, row in
            frame.columns.reduce(sum) { sum, column in sum + Int(colour(column: column, row: row).alpha) }
        }
    }

    /// How much is drawn in the whole image: the sum of its pixels' opacity.
    package var ink: Int {
        ink(inside: PixelFrame(left: 0, top: 0, width: width, height: height))
    }

    /// The columns, left first, with a pixel in `row` that is drawn in a colour close to `colour`.
    package func columns(in row: Int, drawnIn colour: SRGBColor, tolerance: Int = 8) -> [Int] {
        (0..<width).filter { column in
            let pixel = self.colour(column: column, row: row)
            return pixel.alpha == 255 && pixel.colour.isClose(to: colour, tolerance: tolerance)
        }
    }

    /// Whether any pixel outside `frame` is not fully transparent.
    package func isVisible(outside frame: PixelFrame) -> Bool {
        (0..<height).contains { row in
            (0..<width).contains { column in
                !(frame.rows.contains(row) && frame.columns.contains(column))
                    && colour(column: column, row: row).alpha > 0
            }
        }
    }

    /// How many pixels past each side of `frame` what's visible reaches: 0 on a side nothing passes. A failed check
    /// that a view stayed inside its frame says by this which side its drawing passed, and how far.
    package func reach(past frame: PixelFrame) -> PixelReach {
        var reach = PixelReach()
        for row in 0..<height {
            for column in 0..<width where colour(column: column, row: row).alpha > 0 {
                reach.left = max(reach.left, frame.left - column)
                reach.right = max(reach.right, column - (frame.left + frame.width - 1))
                reach.top = max(reach.top, frame.top - row)
                reach.bottom = max(reach.bottom, row - (frame.top + frame.height - 1))
            }
        }
        return reach
    }

    /// Whether any pixel in the rows just above and just below `frame`, across its middle half, is not fully
    /// transparent: where a shadow shows, and nothing else a surface draws reaches.
    package func isVisible(justOutside frame: PixelFrame) -> Bool {
        let columns = (frame.left + frame.width / 4)..<(frame.left + frame.width * 3 / 4)
        return [frame.top - 1, frame.top + frame.height].contains { row in
            columns.contains { column in colour(column: column, row: row).alpha > 0 }
        }
    }

    /// Whether `other` is the same size and every one of its pixels has the same colour and opacity as this one's:
    /// two drawings of one thing.
    package func matches(_ other: Pixels) -> Bool {
        guard width == other.width, height == other.height else { return false }
        return (0..<height).allSatisfy { row in
            (0..<width).allSatisfy { column in
                let mine = colour(column: column, row: row)
                let theirs = other.colour(column: column, row: row)
                return mine.colour == theirs.colour && mine.alpha == theirs.alpha
            }
        }
    }
}

extension Pixels: CustomStringConvertible, CustomReflectable {
    /// Its size, as a failed check prints a drawing it read: a line, not its bytes.
    package var description: String {
        "\(width) by \(height) pixels"
    }

    /// Its size alone, as a failed check expands a drawing it read: a phone screen's bytes, a million numbers, would
    /// fill the test log.
    package var customMirror: Mirror {
        Mirror(self, children: ["width": width, "height": height])
    }
}

/// How many pixels a drawing reaches past each side of a frame (``Pixels/reach(past:)``): 0 on a side it doesn't.
package struct PixelReach: Equatable, CustomStringConvertible {
    package var left = 0
    package var top = 0
    package var right = 0
    package var bottom = 0

    /// Reaching past no side.
    package init() {}

    /// Reaching `left`, `top`, `right` and `bottom` pixels past those sides.
    package init(left: Int, top: Int, right: Int, bottom: Int) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    /// The sides it passes and by how many pixels, as "4 past the left, 3 past the bottom", or "inside".
    package var description: String {
        let passed = [("left", left), ("top", top), ("right", right), ("bottom", bottom)].filter { $0.1 > 0 }
        return passed.isEmpty ? "inside" : passed.map { "\($0.1) past the \($0.0)" }.joined(separator: ", ")
    }
}

/// A rectangle of whole pixels, or of whole points before it's scaled.
package struct PixelFrame {
    package var left: Int
    package var top: Int
    package var width: Int
    package var height: Int

    /// The frame `width` by `height` pixels whose top-left pixel is at `left`, `top`.
    package init(left: Int, top: Int, width: Int, height: Int) {
        self.left = left
        self.top = top
        self.width = width
        self.height = height
    }

    /// The columns it covers.
    package var columns: Range<Int> {
        left..<left + width
    }

    /// The rows it covers.
    package var rows: Range<Int> {
        top..<top + height
    }

    /// The middle pixel.
    package var centre: (column: Int, row: Int) {
        (left + width / 2, top + height / 2)
    }

    /// This frame, given in points, in the pixels of an image drawn at `scale` pixels a point.
    package func scaled(by scale: Int) -> PixelFrame {
        PixelFrame(left: left * scale, top: top * scale, width: width * scale, height: height * scale)
    }
}

extension SRGBColor {
    /// Whether each channel is within `tolerance` of `other`'s, as colour management may round a channel or two.
    package func isClose(to other: SRGBColor, tolerance: Int = 3) -> Bool {
        abs(Int(red) - Int(other.red)) <= tolerance
            && abs(Int(green) - Int(other.green)) <= tolerance
            && abs(Int(blue) - Int(other.blue)) <= tolerance
    }
}
