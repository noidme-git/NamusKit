import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A collapsible section among a template's sections, drawn: its header's words and chevron at the card's inner margins
/// where the sections are grouped, and no line under it, as no other section has one.
extension TemplateSectionsTests {
    /// One collapsible section in `style`, open where `isExpanded`, whose row is a red bar across its width.
    static func collapsible(isExpanded: Bool, style: TemplateSectionStyle = .grouped) -> some View {
        TemplateSectionList(
            sections: Section {
                TemplateDrawing.bar(ComponentDirection.red)
            } header: {
                Text(verbatim: "Advanced")
            }
            .collapsibleSection(isExpanded: .constant(isExpanded)),
            style: style
        )
        .frame(width: 320)
    }

    /// The columns of `row` anything is drawn in.
    static func inkedColumns(_ pixels: Pixels, row: Int) -> [Int] {
        (0..<pixels.width).filter { pixels.colour(column: $0, row: row).alpha > 0 }
    }

    /// The rows drawn across nearly the whole width: a line, such as a separator.
    static func lines(in pixels: Pixels) -> [Int] {
        (0..<pixels.height).filter { inkedColumns(pixels, row: $0).count > pixels.width * 9 / 10 }
    }

    /// The chevron sat against the card's outer edge, where a plain header's words stop at its inner margin.
    @Test(
        "Grouped, a collapsible header's chevron ends at the card's inner margin, where its row's do",
        arguments: ComponentDirection.directions
    )
    func chevronAtInnerMargin(direction: LayoutDirection) throws {
        let open = try TemplateDrawing.draw(Self.collapsible(isExpanded: true), direction: direction)
        let barRow = try #require(open.rows(showing: ComponentDirection.red).first)
        let bar = (0..<open.width).filter { open.shows(ComponentDirection.red, column: $0, row: barRow) }
        let barStart = try #require(bar.first)
        let barEnd = try #require(bar.last)
        // Closed, only the header draws: its words at the leading side and the chevron at the trailing side.
        let closed = try TemplateDrawing.draw(Self.collapsible(isExpanded: false), direction: direction)
        let lines = Self.lines(in: closed)
        let header = (0..<closed.height).filter { !lines.contains($0) }.flatMap { Self.inkedColumns(closed, row: $0) }
        let first = try #require(header.min())
        let last = try #require(header.max())
        let inset = Int(Theme.Family.solid.theme.spacing.medium)
        // The trailing side's ink stops at the bar's edge, within a symbol's side bearing, never past it.
        let (chevronEdge, barTrailing, wordsEdge, barLeading) = direction == .leftToRight
            ? (last, barEnd, first, barStart)
            : (open.width - 1 - first, open.width - 1 - barStart, open.width - 1 - last, open.width - 1 - barEnd)
        #expect(chevronEdge <= barTrailing, "chevron to \(chevronEdge), bar to \(barTrailing), \(direction)")
        #expect(barTrailing - chevronEdge < inset, "chevron to \(chevronEdge), bar to \(barTrailing), \(direction)")
        #expect(abs(wordsEdge - barLeading) < inset / 2, "words from \(wordsEdge), bar from \(barLeading)")
    }

    /// A line ran under the section, across the card's outer width, below the card open and the header closed.
    @Test("No line runs under a collapsible section, open or closed, in either style", arguments: [
        (TemplateSectionStyle.grouped, false), (.grouped, true), (.plain, false), (.plain, true)
    ])
    func noLineUnder(style: TemplateSectionStyle, isExpanded: Bool) throws {
        let pixels = try TemplateDrawing.draw(Self.collapsible(isExpanded: isExpanded, style: style))
        // Open, the row's bar, and the card around it where it's grouped, fill the width: a line is one further down
        // than the row's own margin under the bar.
        let rowEnd = (pixels.rows(showing: ComponentDirection.red).last ?? -1)
            + Int(Theme.Family.solid.theme.spacing.small)
        let lines = Self.lines(in: pixels).filter { $0 > rowEnd }
        #expect(lines.isEmpty, "\(style), \(isExpanded ? "open" : "closed"): lines at \(lines)")
    }
}
