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
}

extension Pixels {
    /// The first and last columns with a pixel showing `colour`; nil where none does.
    func columns(showing colour: SRGBColor) -> ClosedRange<Int>? {
        let columns = (0..<width).filter { column in
            (0..<height).contains { row in shows(colour, column: column, row: row) }
        }
        guard let first = columns.first, let last = columns.last else { return nil }
        return first...last
    }

    /// The first and last rows with a pixel showing `colour`; nil where none does.
    func rows(showing colour: SRGBColor) -> ClosedRange<Int>? {
        let rows = (0..<height).filter { row in
            (0..<width).contains { column in shows(colour, column: column, row: row) }
        }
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
