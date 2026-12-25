import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where one part of a drawing sits against another, each found by a colour only it draws, in the reading order of the
/// direction it was drawn in: after the other on its line, or under it, lined up on an edge or in the middle. So a
/// test checks how a component arranges its parts at a text size, as people see them, in either direction.
enum PartPlacement: Equatable, CustomStringConvertible {
    /// On the other part's line, after it in the reading order.
    case after
    /// Wholly under the other part, lined up with it at the leading edge, in the middle or at the trailing edge, the
    /// first of those that holds; nil where none does.
    case below(HorizontalAlignment?)
    /// Neither: over the other part, before it, or above it.
    case elsewhere

    var description: String {
        switch self {
        case .after: "after"
        case .below(let alignment): "below, \(Self.name(of: alignment))"
        case .elsewhere: "elsewhere"
        }
    }

    /// How far apart, in pixels at two a point, two probes' edges may be and still line up when they're words of two
    /// text sizes: a glyph starts a little after its frame, more in a larger size. A toast's words and its action,
    /// drawn at the leading edge, start 1 pixel apart right to left and 2 left to right.
    static let textTolerance = 3

    /// How far apart, in pixels at two a point, two parts' words in Devanagari, Tamil and Telugu drawn at `textSize`
    /// may start or end and still line up: as far as a bare text's ink reaches past its frame at the default size
    /// (``ScriptDrawing/textOverhang``), grown as the text is drawn larger, since those scripts' glyphs start and end
    /// their ink at differing distances from it, further in a larger size. Stacked right to left, a unit price's ink
    /// ends 4 pixels past its price's in Hindi, 1 in Telugu and none in Tamil; at the largest size, which draws body
    /// text about three times as large, a checkbox's label in Hindi ends 13 pixels past its mark.
    static func scriptTextTolerance(at textSize: DynamicTypeSize) -> Int {
        let tolerance = CGFloat(ScriptDrawing.textOverhang * ScriptDrawing.scale)
        return Int((tolerance * OffscreenDrawing.textScale(at: textSize)).rounded(.up))
    }

    /// Where the part drawn in `colour` sits against the part drawn in `other`, in `pixels` drawn in `direction`.
    /// Edges, or middles, within `tolerance` pixels of each other line up: one by default, for shapes,
    /// ``textTolerance`` for words, and ``scriptTextTolerance(at:)`` for words in Devanagari, Tamil and Telugu.
    static func of(
        _ colour: SRGBColor,
        against other: SRGBColor,
        in pixels: Pixels,
        direction: LayoutDirection,
        tolerance: Int = 1,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> PartPlacement {
        let part = try #require(Extent(colour, in: pixels), "the part draws", sourceLocation: sourceLocation)
        let first = try #require(Extent(other, in: pixels), "the other part draws", sourceLocation: sourceLocation)
        if part.rows.lowerBound > first.rows.upperBound {
            return .below(part.alignment(with: first, direction: direction, tolerance: tolerance))
        }
        guard part.rows.overlaps(first.rows) else { return .elsewhere }
        let isAfter = direction == .leftToRight
            ? part.columns.lowerBound > first.columns.upperBound
            : part.columns.upperBound < first.columns.lowerBound
        return isAfter ? .after : .elsewhere
    }

    /// How an alignment reads in a failure.
    private static func name(of alignment: HorizontalAlignment?) -> String {
        switch alignment {
        case HorizontalAlignment.leading?: "at the leading edge"
        case HorizontalAlignment.center?: "in the middle"
        case HorizontalAlignment.trailing?: "at the trailing edge"
        default: "lined up nowhere"
        }
    }
}

/// The columns and rows of a drawing's pixels that show one colour.
private struct Extent {
    let columns: ClosedRange<Int>
    let rows: ClosedRange<Int>

    /// Where `pixels` show `colour`; nil where none does.
    init?(_ colour: SRGBColor, in pixels: Pixels) {
        var columns: ClosedRange<Int>?
        var rows: ClosedRange<Int>?
        for row in 0..<pixels.height {
            for column in 0..<pixels.width where pixels.shows(colour, column: column, row: row) {
                columns = min(columns?.lowerBound ?? column, column)...max(columns?.upperBound ?? column, column)
                rows = min(rows?.lowerBound ?? row, row)...max(rows?.upperBound ?? row, row)
            }
        }
        guard let columns, let rows else { return nil }
        self.columns = columns
        self.rows = rows
    }

    /// The edge, or the middle, this part lines up with `other` on, in the reading order of `direction`: the leading
    /// edge first, then the middle, then the trailing edge; nil where none is within `tolerance` pixels.
    func alignment(with other: Extent, direction: LayoutDirection, tolerance: Int) -> HorizontalAlignment? {
        let isLeftToRight = direction == .leftToRight
        let leading = isLeftToRight ? (columns.lowerBound, other.columns.lowerBound)
            : (columns.upperBound, other.columns.upperBound)
        let trailing = isLeftToRight ? (columns.upperBound, other.columns.upperBound)
            : (columns.lowerBound, other.columns.lowerBound)
        // Twice each middle, so a middle between two pixels stays a whole number.
        let middles = (columns.lowerBound + columns.upperBound, other.columns.lowerBound + other.columns.upperBound)
        if abs(leading.0 - leading.1) <= tolerance {
            return .leading
        }
        if abs(middles.0 - middles.1) <= tolerance * 2 {
            return .center
        }
        if abs(trailing.0 - trailing.1) <= tolerance {
            return .trailing
        }
        return nil
    }
}
