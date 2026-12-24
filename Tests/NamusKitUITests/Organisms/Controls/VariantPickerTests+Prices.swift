import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A variant picker's options with prices of their own: the price under the option's name, a discount badge where it
/// sold for more, as chips and as tiles.
extension VariantPickerTests {
    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    /// A phone's storage: the first at the product's price, the second dearer and on sale, the third dearer and out of
    /// stock.
    static let storage = VariantDimension(
        id: "storage",
        title: Text(verbatim: "Storage"),
        options: [
            .init(id: "128", name: Text(verbatim: "128 GB")),
            .init(
                id: "256",
                name: Text(verbatim: "256 GB"),
                price: rupees(79_900),
                originalPrice: rupees(88_900)
            ),
            .init(id: "512", name: Text(verbatim: "512 GB"), stock: .outOfStock, price: rupees(99_900))
        ]
    )

    /// A phone's colours, each with its own price, the second on sale.
    static let finish = VariantDimension(
        id: "finish",
        title: Text(verbatim: "Finish"),
        options: [
            .init(id: "black", name: Text(verbatim: "Black"), swatch: .color(.black), price: rupees(79_900)),
            .init(
                id: "blue",
                name: Text(verbatim: "Blue"),
                swatch: .color(.blue),
                price: rupees(79_900),
                originalPrice: rupees(88_900)
            )
        ]
    )

    @Test("Only an option whose price differs shows one: its own, with the price it sold at where it's on sale")
    func optionPrices() {
        let prices = VariantPickerLook.prices(of: Self.storage)
        #expect(prices["128"] == nil, "the product's own price: nothing shown")
        #expect(prices["256"] == OptionPrice(price: Self.rupees(79_900), originalPrice: Self.rupees(88_900)))
        #expect(prices["512"] == OptionPrice(price: Self.rupees(99_900), originalPrice: nil))
        #expect(VariantPickerLook.prices(of: Self.size).isEmpty, "sizes at the product's price")
    }

    @Test("An option's price reads as its amount, then its discount: 79,900 Indian rupees, 10 percent off")
    func spokenPrice() {
        let onSale = OptionPrice(price: Self.rupees(79_900), originalPrice: Self.rupees(88_900))
        #expect(OptionPriceLook.spoken(onSale).spokenWords == "79,900 Indian rupees, 10 percent off")
        let plain = OptionPrice(price: Self.rupees(99_900), originalPrice: nil)
        #expect(OptionPriceLook.spoken(plain).spokenWords == "99,900 Indian rupees")
        let dearer = OptionPrice(price: Self.rupees(99_900), originalPrice: Self.rupees(89_900))
        #expect(OptionPriceLook.spoken(dearer).spokenWords == "99,900 Indian rupees", "no discount to show")
    }

    /// A storage's own price never showed: its chip read its name alone, whatever the app gave.
    @Test("As chips, a priced option reads its name, its price and its discount; Voice Control answers to the name")
    func chipPrices() {
        let applied = AppliedAccessibilityReading.values(
            in: VariantPicker([Self.storage], selection: .constant(["storage": "256"])).frame(width: 360)
        )
        let onSale = OptionPriceLook.accessibility(
            OptionPrice(price: Self.rupees(79_900), originalPrice: Self.rupees(88_900))
        )
        #expect(applied.contains(onSale), "the price under 256 GB, read after its name")
        #expect(AccessibilityWords(onSale).label == "79,900 Indian rupees, 10 percent off")
        let named = ChipGroupLook.chipAccessibility(isUnavailable: false, countedTitle: Text(verbatim: "256 GB"))
        #expect(applied.contains(named), "Voice Control answers to 256 GB alone")
        let soldOut = ChipGroupLook.chipAccessibility(isUnavailable: true, countedTitle: Text(verbatim: "512 GB"))
        #expect(applied.contains(soldOut), "out of stock: struck through, read Unavailable, its price too")
        #expect(applied.contains(ChipGroupLook.chipAccessibility(isUnavailable: false)), "128 GB, by its name alone")
        let plain = AppliedAccessibilityReading.values(
            in: VariantPicker([Self.size], selection: .constant([:])).frame(width: 360)
        )
        #expect(!plain.contains { $0.label.words?.spokenEnglish?.contains("rupees") == true }, "no price, none read")
    }

    @Test("As tiles, a priced option reads its name, its price and its discount")
    func tilePrices() {
        let words = AppliedAccessibilityReading.values(
            in: VariantPicker([Self.finish], selection: .constant(["finish": "black"])).swatchStyle(.tile)
        )
        .map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "Black, 79,900 Indian rupees" })
        #expect(words.contains { $0.label == "Blue, 79,900 Indian rupees, 10 percent off" })
    }

    @Test("A price drawn struck through draws apart from one that isn't")
    func struckPrice() throws {
        func drawn(isStruck: Bool) throws -> Pixels {
            try ComponentDirection.draw(
                OptionPriceLine(OptionPrice(price: Self.rupees(99_900), originalPrice: nil), isStruck: isStruck),
                in: .solid,
                direction: .leftToRight
            )
        }
        #expect(try drawn(isStruck: true) != drawn(isStruck: false))
    }

    /// Only the price line was drawn struck, on its own: a chip that stopped striking its price while out of stock, its
    /// name still struck, passed every test.
    @Test("Out of stock, a chip strikes its price through with its name")
    func chipStrikesPrice() throws {
        let option = FilterFacet.Option(id: "512", title: Text(verbatim: "512 GB"))
        let price = OptionPrice(price: Self.rupees(99_900), originalPrice: nil)
        func drawn(_ view: some View) throws -> Pixels {
            try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        }
        let chip = try drawn(
            ChipGroupOptionLabel(option: option, isUnavailable: true, unavailableWords: nil, price: price)
        )
        #expect(try chip == drawn(StruckOptionWords(option: option, price: price, isPriceStruck: true)))
        #expect(try chip != drawn(StruckOptionWords(option: option, price: price, isPriceStruck: false)))
    }

    @Test(
        "Priced chips and tiles draw whole from the leading edge, in every theme and either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func pricesDraw(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            VStack {
                VariantPicker([Self.storage], selection: .constant(["storage": "256"]))
                VariantPicker([Self.finish], selection: .constant(["finish": "blue"])).swatchStyle(.tile)
            }
            .frame(width: 360)
            .padding(20),
            width: 400,
            height: 520,
            family: family,
            direction: direction
        )
    }

    @Test("Priced chips wrap inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func pricesLargest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            VariantPicker([Self.storage], selection: .constant(["storage": "256"])),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Priced tiles, one with its discount badge, stay inside a narrow screen",
        arguments: ScriptRenderingTests.textSizes
    )
    func tilePricesLargest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            VariantPicker([Self.finish], selection: .constant(["finish": "blue"])).swatchStyle(.tile),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}

/// An out-of-stock option's words as its chip should draw them: its name struck through, over its price, struck or
/// not, the theme's least space apart.
private struct StruckOptionWords: View {
    let option: FilterFacet.Option
    let price: OptionPrice
    let isPriceStruck: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            ChipGroupLook.title(of: option, isUnavailable: true, unavailableWords: nil)
            OptionPriceLine(price, isStruck: isPriceStruck)
        }
    }
}
