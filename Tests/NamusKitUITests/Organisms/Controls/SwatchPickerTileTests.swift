import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A swatch picker in the tile style: a larger photo or colour for each option, its name and its price under it, in one
/// row that scrolls.
@MainActor
struct SwatchPickerTileTests {
    static let red = Color(red: 1, green: 0, blue: 0)
    static let blue = Color(red: 0, green: 0, blue: 1)

    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    /// `count` options in red and blue by turn, each priced from ₹79,900 up by ₹10,000, with those in `unavailable`
    /// out of stock.
    static func options(_ count: Int, unavailable: Set<Int> = [], priced: Bool = true) -> [SwatchPicker.Option] {
        (0..<count).map { index in
            SwatchPicker.Option(
                id: "colour\(index)",
                name: Text(verbatim: "Colour \(index)"),
                fill: .color(index.isMultiple(of: 2) ? red : blue),
                isAvailable: !unavailable.contains(index),
                price: priced ? rupees(79_900 + Decimal(index) * 10_000) : nil
            )
        }
    }

    static func picker(_ options: [SwatchPicker.Option], chosen: String? = nil) -> some View {
        SwatchPicker(String("Colour"), options: options, selection: .constant(chosen))
    }

    static func words(_ view: some View) -> [AccessibilityWords] {
        AppliedAccessibilityReading.values(in: view).map(AccessibilityWords.init)
    }

    @Test("Each tile reads its name, then its price, and selected while chosen; Voice Control answers to its name")
    func tileWords() throws {
        let words = Self.words(Self.picker(Self.options(2), chosen: "colour0").swatchStyle(.tile))
        let chosen = try #require(words.first { $0.label == "Colour 0, 79,900 Indian rupees" })
        #expect(chosen.inputLabels == ["Colour 0"])
        let applied = AppliedAccessibilityReading.values(
            in: Self.picker(Self.options(2), chosen: "colour0").swatchStyle(.tile)
        )
        #expect(applied.contains { $0.traits == .isSelected && AccessibilityWords($0).label == chosen.label })
        #expect(words.contains { $0.label == "Colour 1, 89,900 Indian rupees" })
    }

    @Test("A tile that can't be had reads Unavailable after its name and price")
    func tileUnavailable() {
        let words = Self.words(Self.picker(Self.options(2, unavailable: [1])).swatchStyle(.tile))
        #expect(words.contains { $0.label == "Colour 1, 89,900 Indian rupees" && $0.value == "Unavailable" })
    }

    @Test("A tile without a price of its own reads its name alone; a mark never reads a price it doesn't show")
    func tileWithoutPrice() {
        let unpriced = Self.words(Self.picker(Self.options(1, priced: false)).swatchStyle(.tile))
        #expect(unpriced.contains { $0.label == "Colour 0" })
        let marks = Self.words(Self.picker(Self.options(1)))
        #expect(marks.contains { $0.label == "Colour 0" })
        #expect(!marks.contains { $0.label?.contains("rupees") == true })
    }

    @Test("A tap on a tile chooses it, written at info by its position, as a swatch's tap is")
    func tileChooses() throws {
        let log = ComponentLog()
        let chosen = HeldValue<String?>(nil)
        let drawn = DrawnAccessibility(
            SwatchPicker(String("Colour"), options: Self.options(3), selection: chosen.binding)
                .swatchStyle(.tile)
                .log(log.log)
        )
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(2) }
        #expect(chosen.value == "colour2")
        #expect(log.written.contains(Written(.info, "chosen index=2")))
    }

    @Test("A tile is larger than a swatch: its photo is the tile side of the picker's tokens")
    func tileIsLarger() throws {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SwatchPickerTokens().tileSide(in: theme) == 72)
        #expect(SwatchPickerTokens(tileSide: 96).tileSide(in: theme) == 96)
        let marks = try #require(OffscreenDrawing.image(of: Self.picker(Self.options(1)).frame(width: 300)))
        let tiles = try #require(
            OffscreenDrawing.image(of: Self.picker(Self.options(1)).swatchStyle(.tile).frame(width: 300))
        )
        #expect(tiles.height > marks.height + 60, "a 72-point photo, with its name and price under it")
    }

    /// A row of tiles is as tall as its tallest, and on iOS the text is large enough that a longer name or price takes
    /// a second line in its tile: the one tile the row is measured against has the longest of the twelve's.
    @Test("Tiles keep to one row that scrolls, where swatches wrap onto more lines")
    func tilesScroll() throws {
        func height(_ options: [SwatchPicker.Option], tiles: Bool) throws -> Int {
            let picker = Self.picker(options)
            let drawn = tiles
                ? OffscreenDrawing.image(of: picker.swatchStyle(.tile).frame(width: 280))
                : OffscreenDrawing.image(of: picker.frame(width: 280))
            return try #require(drawn).height
        }
        let twelve = Self.options(12)
        #expect(try height(twelve, tiles: false) > height(Array(twelve.prefix(1)), tiles: false), "swatches wrap")
        #expect(try height(twelve, tiles: true) == height(Array(twelve.suffix(1)), tiles: true), "tiles keep one row")
    }

    @Test(
        "The tiles run from the leading edge, the first before the second, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = Self.picker(Self.options(2)).swatchStyle(.tile).frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: picker,
            family: family,
            direction: direction
        )
    }

    @Test("A tile that can't be had is dimmed as well as struck through, so it reads apart without colour")
    func unavailableDimmed() throws {
        let probe = ComponentDirection.red
        func showsProbe(available: Bool) throws -> Bool {
            let option = SwatchPicker.Option(
                id: "one",
                name: Text(verbatim: "Red"),
                fill: .color(Color(probe)),
                isAvailable: available,
                price: Self.rupees(499)
            )
            // On white: drawn on nothing, a dimmed pixel keeps its colour and only turns see-through.
            let picker = SwatchPicker(String("Colour"), options: [option], selection: .constant(nil))
                .swatchStyle(.tile)
                .background(Color.white)
            let pixels = try ComponentDirection.draw(picker, in: .solid, direction: .leftToRight)
            return !pixels.rows(showing: probe).isEmpty
        }
        #expect(try showsProbe(available: true))
        #expect(try !showsProbe(available: false), "dimmed: the photo's colour no longer shows as it is")
    }

    @Test(
        "A tile's name in each script wraps whole under its photo, and its price draws in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { name in
            SwatchPicker(
                Text(verbatim: "Colour"),
                options: [SwatchPicker.Option(id: "one", name: name, fill: .color(Self.red), price: Self.rupees(777))],
                selection: .constant("one")
            )
            .swatchStyle(.tile)
        }
        try ComponentScripts.expectNativeDigits(
            Self.picker([
                SwatchPicker.Option(
                    id: "one",
                    name: Text(verbatim: "One"),
                    fill: .color(Self.red),
                    price: Self.rupees(777)
                )
            ])
            .swatchStyle(.tile),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("A variant's own price reaches its tile: a variant picker draws its colours through the swatch picker")
    func variantPrices() {
        let dimension = VariantDimension(
            id: "colour",
            title: Text(verbatim: "Colour"),
            options: [
                VariantDimension.Option(
                    id: "black",
                    name: Text(verbatim: "Black"),
                    swatch: .color(Self.red),
                    price: Self.rupees(79_900)
                ),
                VariantDimension.Option(
                    id: "white",
                    name: Text(verbatim: "White"),
                    swatch: .color(Self.blue),
                    stock: .outOfStock
                )
            ]
        )
        let tiles = Self.words(SwatchPicker(dimension, selection: .constant("black")).swatchStyle(.tile))
        #expect(tiles.contains { $0.label == "Black, 79,900 Indian rupees" })
        #expect(tiles.contains { $0.label == "White" && $0.value == "Unavailable" })
        let throughVariants = Self.words(
            VariantPicker([dimension], selection: .constant(["colour": "black"])).swatchStyle(.tile)
        )
        #expect(throughVariants.contains { $0.label == "Black, 79,900 Indian rupees" })
    }
}
