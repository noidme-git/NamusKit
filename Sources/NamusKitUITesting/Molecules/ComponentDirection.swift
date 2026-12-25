import NamusKitCore
import SwiftUI
import Testing
import NamusKitUI

/// How the component tests check that a component lays out from the leading edge, in every built-in theme: a part is
/// found by a colour only it draws, and its middle compared with the middle of everything the component draws.
///
/// The parts the app gives, such as a title or a summary, are found by a probe: solid squares in a colour no theme
/// uses, which the component keeps, as a `Text`'s own colour wins over the colour around it.
@MainActor
package enum ComponentDirection {
    /// A colour no theme draws with: the first probe.
    package static let red = SRGBColor(red: 255, green: 0, blue: 0)
    /// A colour no theme draws with: the second probe.
    package static let blue = SRGBColor(red: 0, green: 0, blue: 255)

    /// Solid squares in `colour`, three unless a test asks for another count, where a component shows the app's words.
    /// Two probes of different lengths that line up in the middle don't also line up at an edge.
    package static func probe(_ colour: SRGBColor, squares: Int = 3) -> Text {
        Text(verbatim: String(repeating: "■", count: squares)).foregroundStyle(Color(colour))
    }

    /// A photo all in `colour`, where a component shows the app's image, such as a face.
    package static func probeImage(_ colour: SRGBColor) throws -> Image {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(
            srgbRed: CGFloat(colour.red) / 255,
            green: CGFloat(colour.green) / 255,
            blue: CGFloat(colour.blue) / 255,
            alpha: 1
        ))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return Image(decorative: try #require(context.makeImage()), scale: 1)
    }

    /// Both directions, left to right first.
    package nonisolated static let directions: [LayoutDirection] = [.leftToRight, .rightToLeft]

    /// `view` drawn in `family`, light, in `direction`, as Reduce Transparency draws it, at two pixels a point.
    package static func draw(_ view: some View, in family: Theme.Family, direction: LayoutDirection) throws -> Pixels {
        let image = try #require(OffscreenDrawing.image(of: framed(view, in: family, direction: direction), scale: 2))
        return try #require(Pixels(image))
    }

    #if os(macOS)
    /// `view` drawn as ``draw(_:in:direction:)`` draws it, once it has settled in a window: what a test of where a
    /// scroll view scrolls to draws, since one drawn alone shows its top.
    package static func drawSettled(
        _ view: some View, in family: Theme.Family, direction: LayoutDirection
    ) throws -> Pixels {
        let framed = framed(view, in: family, direction: direction)
        let image = try #require(OffscreenDrawing.settledImage(of: framed, scale: 2))
        return try #require(Pixels(image))
    }
    #endif

    /// `view` with 8 points of room around it, in `family`, light, in `direction`, as Reduce Transparency draws it.
    private static func framed(_ view: some View, in family: Theme.Family, direction: LayoutDirection) -> some View {
        view
            .padding(8)
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
            .environment(\._accessibilityReduceTransparency, true)
    }

    /// The middle of the columns anything is drawn in.
    package static func inkCentre(of pixels: Pixels) throws -> Double {
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).alpha > 0 }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        return Double(first + last) / 2
    }

    /// Checks that `colour`, drawn by one part of `view`, falls on the side its layout puts it: before the middle of
    /// what the view draws where `isLeading`, after it otherwise, in the reading order of `direction`; so on the left
    /// left to right and on the right right to left for a leading part.
    package static func expect(
        _ colour: SRGBColor,
        isLeading: Bool,
        in view: some View,
        family: Theme.Family,
        direction: LayoutDirection,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let pixels = try draw(view, in: family, direction: direction)
        let part = try #require(pixels.centreColumn(of: colour), "the part draws", sourceLocation: sourceLocation)
        let middle = try inkCentre(of: pixels)
        let isLeft = part < middle
        let shouldBeLeft = isLeading == (direction == .leftToRight)
        #expect(
            isLeft == shouldBeLeft,
            "\(family), \(direction): part at \(part), middle at \(middle)",
            sourceLocation: sourceLocation
        )
    }

    /// Checks that `first` falls before `second` in the reading order of `direction`, in `family`.
    package static func expect(
        _ first: SRGBColor,
        before second: SRGBColor,
        in view: some View,
        family: Theme.Family,
        direction: LayoutDirection,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let pixels = try draw(view, in: family, direction: direction)
        let one = try #require(pixels.centreColumn(of: first), "the first part draws", sourceLocation: sourceLocation)
        let other = try #require(
            pixels.centreColumn(of: second),
            "the second part draws",
            sourceLocation: sourceLocation
        )
        let isOrdered = direction == .leftToRight ? one < other : one > other
        #expect(isOrdered, "\(family), \(direction): \(one) and \(other)", sourceLocation: sourceLocation)
    }

    /// Checks that `view`, drawn `width` points wide and `height` tall, or as tall as it is at that width where
    /// `height` is nil, in `family` in `direction`, draws something and keeps it inside its frame.
    package static func expectDraws(
        _ view: some View,
        width: CGFloat,
        height: CGFloat?,
        family: Theme.Family,
        direction: LayoutDirection,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let pixels = try draw(view.frame(width: width, height: height), in: family, direction: direction)
        // The 8 points of room around the view, at two pixels a point.
        let margin = 16
        let frame = PixelFrame(
            left: margin,
            top: margin,
            width: Int(width) * 2,
            height: height.map { Int($0) * 2 } ?? pixels.height - 2 * margin
        )
        #expect(pixels.isVisible(inside: frame), "\(family), \(direction)", sourceLocation: sourceLocation)
        #expect(
            !pixels.isVisible(outside: frame),
            "\(family), \(direction): \(pixels.reach(past: frame))",
            sourceLocation: sourceLocation
        )
    }

    /// `view` drawn in `family`, light, in `direction`, and the middle column, from 0 to 1 across it, of its pixels in
    /// `colour`.
    package static func centre(
        of colour: SRGBColor,
        in view: some View,
        family: Theme.Family,
        direction: LayoutDirection
    ) throws -> Double? {
        let drawn = view
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
        let pixels = try #require(OffscreenDrawing.image(of: drawn).flatMap(Pixels.init))
        return pixels.centreColumn(of: colour).map { $0 / Double(pixels.width) }
    }
}

/// What a test hears announced.
@MainActor
package final class HeardAnnouncements {
    /// The announcements, first first.
    package var words: [String] = []

    /// Nothing heard yet.
    package init() {}

    /// Records `words`.
    package func announce(_ words: String) {
        self.words.append(words)
    }
}

/// Where a test reads what a component wrote to its log.
@MainActor
package struct ComponentLog {
    /// The sink the log writes to.
    package let sink = InMemoryLogSink()

    /// A log with nothing written yet.
    package init() {}

    /// A log that keeps every level.
    package var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug)
    }

    /// What was written, as level and message, first first.
    package var written: [Written] {
        sink.entries.map { Written($0) }
    }
}
