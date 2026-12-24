import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A shelf as it's drawn: its cards as wide as its columns say, its first card first and its title at the leading
/// edge either way round, the app's empty line, and its words in other scripts at every text size.
extension ShelfTests {
    /// The width, in points, of `colour` across the middle row it shows in `pixels`, drawn at two pixels a point.
    static func drawnWidth(of colour: SRGBColor, in pixels: Pixels) throws -> Double {
        let rows = pixels.rows(showing: colour)
        let row = try #require(rows.dropFirst(rows.count / 2).first)
        return Double(pixels.columns(in: row, drawnIn: colour).count) / 2
    }

    @Test("A card is drawn as wide as the columns say, alone too, and wider at the largest text size")
    func cardsDrawn() throws {
        func width(of items: [Item], textSize: DynamicTypeSize = .large) throws -> Double {
            let shelf = Self.shelf(items: items).environment(\.dynamicTypeSize, textSize)
            let pixels = try ComponentDirection.draw(shelf, in: .solid, direction: .leftToRight)
            return try Self.drawnWidth(of: ComponentDirection.red, in: pixels)
        }
        let expected = Self.columns(in: Self.phone, sizeClass: nil)
        #expect(abs(try width(of: Self.probed) - expected.cardWidth) <= 1)
        #expect(abs(try width(of: [Self.probed[0]]) - expected.cardWidth) <= 1, "one item isn't stretched")
        let large = Self.columns(in: Self.phone, sizeClass: nil, stacksContent: true)
        #expect(abs(try width(of: Self.probed, textSize: .accessibility5) - large.cardWidth) <= 1)
    }

    @Test("A card is drawn narrower where the theme shows more of the next one")
    func peekShareDrawn() throws {
        let tokens = ShelfTokens(peekShare: 0.5)
        let shelf = Self.shelf(items: Self.probed).componentTokens(\.shelf, tokens)
        let pixels = try ComponentDirection.draw(shelf, in: .solid, direction: .leftToRight)
        let expected = Self.columns(in: Self.phone, sizeClass: nil, tokens: tokens)
        #expect(abs(try Self.drawnWidth(of: ComponentDirection.red, in: pixels) - expected.cardWidth) <= 1)
        #expect(expected.cardWidth < Self.columns(in: Self.phone, sizeClass: nil).cardWidth - 10)
    }

    @Test(
        "Its first card comes first, and its title starts at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func order(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: Self.shelf(items: Self.probed),
            family: family,
            direction: direction
        )
        // Over the app's empty line, which starts at the same edge.
        let titled = Shelf(
            ComponentDirection.probe(ComponentDirection.red),
            items: [Item](),
            phase: .empty,
            empty: Self.emptyLine
        ) {
            Color($0.colour)
        }
        .frame(width: Self.phone)
        try ComponentDirection.expect(ComponentDirection.red, isLeading: true, in: titled, family: family,
                                      direction: direction)
    }

    @Test("The app's empty line shows under the title, in the quieter text colour; without one, nothing shows")
    func emptyLine() throws {
        let shelf = Self.shelf(.empty, items: [], empty: Self.emptyLine)
        let pixels = try ComponentDirection.draw(shelf, in: .solid, direction: .leftToRight)
        let quieter = Theme.Family.solid.theme.palette(for: .light).secondaryText
        #expect(!pixels.rows(showing: quieter).isEmpty)
        #expect(OffscreenDrawing.image(of: Self.shelf(.empty, items: [])) == nil)
    }

    @Test(
        "Its title and failure line in Hindi, Tamil and Telugu show whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            Shelf(title, items: [Item](), phase: .failed, failure: title) { Color($0.colour) } onRetry: {}
        }
    }
}
