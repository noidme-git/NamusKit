import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A search suggestion with a small photo, such as a product's, loaded through the app's image loader in place of its
/// kind's symbol: what's drawn, either way round, what VoiceOver reads, and what's written.
@MainActor
struct SearchSuggestionRowPhotoTests {
    static let photo = ImageReference(id: "product-42-photo")

    /// A suggestion row with a scope, doing nothing when chosen.
    static var row: SearchSuggestionRow {
        SearchSuggestionRow(String("Wireless earbuds"), scope: Text(verbatim: "in Audio"), index: 0) {}
    }

    /// A suggestion row whose words all matched, so the only marks drawn in the icons' colour are its kind's symbol.
    static var plainRow: SearchSuggestionRow {
        SearchSuggestionRow(String("Wireless earbuds"), highlights: [0..<16], index: 0) {}
    }

    /// `view` drawn in `family` and `direction` with a loader that hasn't answered yet, as a photo loading shows.
    static func drawn(_ view: some View, family: Theme.Family, direction: LayoutDirection) throws -> Pixels {
        try ComponentDirection.draw(
            view.frame(width: 300).environment(\.imageLoader, FakeImageLoader(.image)),
            in: family,
            direction: direction
        )
    }

    @Test(
        "The photo stands in the kind's symbol's place, at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func replacesTheSymbol(family: Theme.Family, direction: LayoutDirection) throws {
        let symbol = family.theme.palette(for: .light).icon
        let plain = try Self.drawn(Self.plainRow, family: family, direction: direction)
        let photo = try Self.drawn(Self.plainRow.photo(Self.photo), family: family, direction: direction)
        let symbolInk = { (pixels: Pixels) in pixels.count(of: symbol, inColumns: 0..<pixels.width) }
        #expect(symbolInk(plain) > 0, "\(family), \(direction)")
        #expect(symbolInk(photo) < symbolInk(plain), "\(family), \(direction): the symbol is gone")
        // The middle of the photo's square, the theme's side for it, is drawn, at the row's leading edge.
        let side = Int(SearchSuggestionRowLook.photoSide(in: ResolvedTheme(theme: family.theme, settings: .standard)))
        let column = direction == .leftToRight ? (8 + side / 2) * 2 : photo.width - (8 + side / 2) * 2
        let row = photo.height / 2
        #expect(photo.colour(column: column, row: row).alpha > 0, "\(family), \(direction)")
    }

    /// The row with a photo and the row without one were two views, so a photo that arrived after the row showed
    /// rebuilt it, and VoiceOver's focus on it went.
    @Test("A photo that arrives after the row shows keeps the row: one layout with the photo or without it")
    func oneLayout() {
        for reference in [Self.photo, nil] as [ImageReference?] {
            let body = SearchSuggestionPhotoRow(row: Self.row, reference: reference).body
            let structure = String(reflecting: type(of: body))
            #expect(structure.hasPrefix("NamusKitUI.SearchSuggestionRowLayout<"), "\(structure)")
        }
    }

    @Test("Without a photo, the row keeps its kind's symbol")
    func noPhotoKeepsTheSymbol() throws {
        let symbol = Theme.Family.glass.theme.palette(for: .light).icon
        let drawn = try Self.drawn(Self.plainRow.photo(nil), family: .glass, direction: .leftToRight)
        let plain = try Self.drawn(Self.plainRow, family: .glass, direction: .leftToRight)
        let symbolInk = { (pixels: Pixels) in pixels.count(of: symbol, inColumns: 0..<pixels.width) }
        #expect(symbolInk(drawn) == symbolInk(plain))
        #expect(symbolInk(drawn) > 0)
    }

    @Test("VoiceOver reads the row as it does without the photo, and never the photo, loading or not")
    func spoken() {
        let reading = SearchSuggestionRowLook.accessibility(
            text: "Wireless earbuds",
            kind: .suggestion,
            scope: Text(verbatim: "in Audio")
        )
        for loader in [FakeImageLoader(.image), nil] as [FakeImageLoader?] {
            let applied = AppliedAccessibilityReading.values(
                in: Self.row.photo(Self.photo).environment(\.imageLoader, loader)
            )
            // The row's button reads its words, and the photo, whatever it shows inside, is hidden as a whole.
            #expect(applied.contains(reading))
            #expect(applied.contains(SearchSuggestionRowLook.photoAccessibility))
            #expect(SearchSuggestionRowLook.photoAccessibility.isHidden)
            #expect(applied.allSatisfy { $0.actions.isEmpty && $0.activation == nil }, "the photo adds no action")
        }
    }

    @Test("The photo is asked for at its square's size, which the theme gives, and drawing it writes nothing")
    func photoSize() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SearchSuggestionRowLook.photoSide(in: theme) == theme.sizes.controlSide(.large))
        let log = ComponentLog()
        _ = Stage(Self.row.photo(Self.photo).log(log.log))
        #expect(log.sink.entries.allSatisfy { $0.category != SearchSuggestionRowEvents.category })
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(Self.photo.id) })
    }

    @Test("A suggestion with a photo stays inside its frame at every text size, its words wrapping beside it",
          arguments: ScriptRenderingTests.textSizes)
    func largeText(textSize: DynamicTypeSize) throws {
        let long = String(repeating: "Wireless earbuds with case ", count: 4)
        try ComponentScripts.expectInside(
            SearchSuggestionRow(long, scope: Text(verbatim: "in Audio"), index: 0) {}.photo(Self.photo),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
