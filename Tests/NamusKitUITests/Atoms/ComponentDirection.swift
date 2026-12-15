import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// How the component tests check that a component lays out from the leading edge, in every built-in theme: a part is
/// found by a colour only it draws, and its middle compared with the middle of everything the component draws.
///
/// The parts the app gives, such as a title or a summary, are found by a probe: solid squares in a colour no theme
/// uses, which the component keeps, as a `Text`'s own colour wins over the colour around it.
@MainActor
enum ComponentDirection {
    /// A colour no theme draws with: the first probe.
    static let red = SRGBColor(red: 255, green: 0, blue: 0)
    /// A colour no theme draws with: the second probe.
    static let blue = SRGBColor(red: 0, green: 0, blue: 255)

    /// Solid squares in `colour`, three unless a test asks for another count, where a component shows the app's words.
    /// Two probes of different lengths that line up in the middle don't also line up at an edge.
    static func probe(_ colour: SRGBColor, squares: Int = 3) -> Text {
        Text(verbatim: String(repeating: "■", count: squares)).foregroundStyle(Color(colour))
    }

    /// A photo all in `colour`, where a component shows the app's image, such as a face.
    static func probeImage(_ colour: SRGBColor) throws -> Image {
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
    nonisolated static let directions: [LayoutDirection] = [.leftToRight, .rightToLeft]

    /// `view` drawn in `family`, light, in `direction`, as Reduce Transparency draws it, at two pixels a point.
    static func draw(_ view: some View, in family: Theme.Family, direction: LayoutDirection) throws -> Pixels {
        let framed = view
            .padding(8)
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
            .environment(\._accessibilityReduceTransparency, true)
        let image = try #require(OffscreenDrawing.image(of: framed, scale: 2))
        return try #require(Pixels(image))
    }

    /// The middle of the columns anything is drawn in.
    static func inkCentre(of pixels: Pixels) throws -> Double {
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
    static func expect(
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
    static func expect(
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

    /// Checks that `view`, drawn in `family` in `direction`, draws something and keeps it inside its frame.
    static func expectDraws(
        _ view: some View,
        width: CGFloat,
        height: CGFloat,
        family: Theme.Family,
        direction: LayoutDirection,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let pixels = try draw(view.frame(width: width, height: height), in: family, direction: direction)
        let frame = PixelFrame(left: 8, top: 8, width: Int(width), height: Int(height)).scaled(by: 2)
        #expect(pixels.isVisible(inside: frame), "\(family), \(direction)", sourceLocation: sourceLocation)
        #expect(!pixels.isVisible(outside: frame), "\(family), \(direction)", sourceLocation: sourceLocation)
    }

    /// `view` drawn in `family`, light, in `direction`, and the middle column, from 0 to 1 across it, of its pixels in
    /// `colour`.
    static func centre(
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

/// How the component tests check a component holding words in Hindi, Tamil and Telugu: drawn whole, inside its frame.
@MainActor
enum ComponentScripts {
    /// A narrow phone's width less its margins, in points: the atoms' fixture, ``ScriptRenderingTests/narrowWidth``.
    static let narrowWidth = ScriptRenderingTests.narrowWidth

    /// Checks, as ``ScriptRenderingTests/checkTitle(_:textSize:width:make:)`` does, that `title` shows whole in the
    /// view `make` builds around it, on a narrow phone at `textSize`.
    static func checkNarrowTitle(_ title: String, textSize: DynamicTypeSize, make: (Text) -> some View) throws {
        try ScriptRenderingTests.checkTitle(title, textSize: textSize, width: narrowWidth, make: make)
    }

    /// Checks that `view`, at `textSize`, `width` points wide or at its ideal width, draws inside its own frame, in
    /// the script's own digits where `locale` writes them.
    static func expectInside(
        _ view: some View,
        textSize: DynamicTypeSize,
        locale: Locale = Locale(identifier: "en_IN"),
        width: CGFloat? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let drawn = try ScriptDrawing.draw(view, textSize: textSize, locale: locale, width: width)
        #expect(drawn.pixels.isVisible(inside: drawn.frame), sourceLocation: sourceLocation)
        #expect(!drawn.overflows, "drawn outside its frame", sourceLocation: sourceLocation)
    }

    /// Checks that `view`'s numbers draw in the script's own digits, not Latin ones, and inside its frame, `width`
    /// points wide or at its ideal width.
    static func expectNativeDigits(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        width: CGFloat? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let native = try ScriptDrawing.draw(view, textSize: textSize, locale: sample.nativeDigits, width: width)
        #expect(native.pixels.isVisible(inside: native.frame), sourceLocation: sourceLocation)
        #expect(!native.overflows, "drawn outside its frame", sourceLocation: sourceLocation)
        let latin = try ScriptDrawing.draw(
            view,
            textSize: textSize,
            locale: ScriptRenderingTests.latinDigits,
            width: width
        )
        #expect(ScriptDrawing.differ(native, latin), "drawn in the script's digits", sourceLocation: sourceLocation)
    }
}

/// What a test hears announced.
@MainActor
final class HeardAnnouncements {
    /// The announcements, first first.
    var words: [String] = []

    /// Records `words`.
    func announce(_ words: String) {
        self.words.append(words)
    }
}

/// Where a test reads what a component wrote to its log.
@MainActor
struct ComponentLog {
    /// The sink the log writes to.
    let sink = InMemoryLogSink()

    /// A log that keeps every level.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug)
    }

    /// What was written, as level and message, first first.
    var written: [LogCoverageTests.Written] {
        sink.entries.map { LogCoverageTests.Written($0) }
    }
}
