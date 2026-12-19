import SwiftUI
import Testing
@testable import NamusKitUI
#if os(macOS)
import AppKit
#endif

/// How the template tests find where a template puts a part: the part is drawn in a probe colour no theme uses, and
/// its columns and rows are read in points, the template drawn at one pixel a point from its top leading corner.
@MainActor
enum TemplateDrawing {
    /// `view` drawn in `family`, light, in `direction`, as Reduce Transparency draws it, at one pixel a point. A theme
    /// the view sets itself wins over `family`'s.
    static func draw(
        _ view: some View,
        in family: Theme.Family = .solid,
        direction: LayoutDirection = .leftToRight
    ) throws -> Pixels {
        let drawn = view
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
            .environment(\._accessibilityReduceTransparency, true)
        let image = try #require(OffscreenDrawing.image(of: drawn, scale: 1))
        return try #require(Pixels(image))
    }

    #if os(macOS)
    /// `view` drawn `size` points in a window, in `family`, light, as Reduce Transparency draws it, at the Mac's own
    /// scale: what draws a `List`'s rows, which a view drawn with no window leaves out on the Mac.
    static func drawInWindow(_ view: some View, size: CGSize, in family: Theme.Family = .solid) throws -> Pixels {
        let host = NSHostingView(
            rootView: view
                .frame(width: size.width, height: size.height)
                .theme(family.theme)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityReduceTransparency, true)
        )
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        defer { window.contentView = nil }
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        host.layoutSubtreeIfNeeded()
        let cache = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds)?.retagging(with: .sRGB))
        host.cacheDisplay(in: host.bounds, to: cache)
        return try #require(cache.cgImage.flatMap(Pixels.init))
    }
    #endif

    /// A bar of `colour` across the width it's given, `height` points tall: a part to find, such as a row.
    static func bar(_ colour: SRGBColor, height: CGFloat = 20) -> some View {
        Color(colour)
            .frame(height: height)
    }

    /// Checks a template drawn in a window at an accessibility text size in `phase`, one in which none of its own
    /// content shows, with its filters in blue and the app's empty and failure content in red: the filters lead the
    /// frame's own column, with nothing drawn above them, and what the frame shows follows them in that column. While
    /// loading, that's the template's placeholder; empty or failed, the app's content, close under the filters rather
    /// than in the middle of the room under a pinned bar, half a screen away.
    static func expectFiltersLead(
        _ pixels: Pixels,
        in phase: ContentPhase,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let filters = try #require(
            pixels.rowSpan(showing: ComponentDirection.blue),
            "\(phase): no filters",
            sourceLocation: sourceLocation
        )
        // The column's edge, under everything the frame draws, shows the screen's background.
        let background = pixels.colour(column: 0, row: pixels.height - 1).colour
        let drawn = pixels.rows(inColumn: pixels.width / 4, notShowing: background)
        #expect(
            drawn.contains { $0 < filters.lowerBound } == false,
            "\(phase): drawn above the filters",
            sourceLocation: sourceLocation
        )
        guard phase != .loading else {
            #expect(
                drawn.contains { $0 > filters.upperBound },
                "loading: no placeholder under the filters",
                sourceLocation: sourceLocation
            )
            return
        }
        let content = try #require(
            pixels.rowSpan(showing: ComponentDirection.red),
            "\(phase): no app content",
            sourceLocation: sourceLocation
        )
        #expect(
            filters.upperBound < content.lowerBound,
            "\(phase): the app's content above the filters",
            sourceLocation: sourceLocation
        )
        #expect(
            (content.lowerBound - filters.upperBound) * 10 < pixels.height,
            "\(phase): the app's content isn't with the filters, in their column",
            sourceLocation: sourceLocation
        )
    }
}

extension Pixels {
    /// The first and last columns with a pixel showing `colour`; nil where none does.
    func columnSpan(showing colour: SRGBColor) -> ClosedRange<Int>? {
        let columns = (0..<width).filter { column in
            (0..<height).contains { row in shows(colour, column: column, row: row) }
        }
        guard let first = columns.first, let last = columns.last else { return nil }
        return first...last
    }

    /// The rows, top first, where the pixel in `column` doesn't show `colour`: where something is drawn there, over a
    /// background of that colour.
    func rows(inColumn column: Int, notShowing colour: SRGBColor) -> [Int] {
        (0..<height).filter { row in !shows(colour, column: column, row: row) }
    }

    /// The first and last of the rows showing `colour` (`rows(showing:)`); nil where none does.
    func rowSpan(showing colour: SRGBColor) -> ClosedRange<Int>? {
        let rows = rows(showing: colour)
        guard let first = rows.first, let last = rows.last else { return nil }
        return first...last
    }

    /// Whether `other` is the same size and every one of its pixels has the same colour and opacity as this one's:
    /// two drawings of one thing.
    func matches(_ other: Pixels) -> Bool {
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
