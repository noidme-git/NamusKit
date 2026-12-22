import Testing
@testable import NamusKitUI

struct StockStatusTests {
    @Test("Only what is in stock here can be bought", arguments: [
        (StockStatus.inStock, true),
        (.limited(remaining: 3), true),
        (.limited(remaining: 1), true),
        (.limited(remaining: 0), false),
        (.limited(remaining: -2), false),
        (.outOfStock, false),
        (.unavailableHere, false)
    ])
    func availability(status: StockStatus, isAvailable: Bool) {
        #expect(status.isAvailable == isAvailable)
    }

    @Test("A limited stock with none left shows as out of stock, and every other status as it is", arguments: [
        (StockStatus.limited(remaining: 0), StockStatus.outOfStock),
        (.limited(remaining: -1), .outOfStock),
        (.limited(remaining: 2), .limited(remaining: 2)),
        (.inStock, .inStock),
        (.outOfStock, .outOfStock),
        (.unavailableHere, .unavailableHere)
    ])
    func resolved(status: StockStatus, shown: StockStatus) {
        #expect(status.resolved == shown)
    }

    /// A product's card and a cart's row each kept their own rule, and stepped one product differently: a sold-out
    /// product still stepped on its card, and a quantity above the stock ran a different range on each.
    @Test("A cart steps from one to the most per order or the stock left, up to what it holds, and not at all sold out",
          arguments: [
        (StockStatus.inStock, 10, 2, 1...10 as ClosedRange<Int>?),
        (.limited(remaining: 3), 10, 2, 1...3),
        (.limited(remaining: 3), 10, 5, 1...5),
        (.limited(remaining: 3), 2, 0, 1...2),
        (.inStock, 0, 0, 1...1),
        (.inStock, 0, 1, 1...1),
        (.limited(remaining: 0), 10, 2, nil),
        (.outOfStock, 10, 2, nil),
        (.unavailableHere, 10, 0, nil)
    ])
    func quantityRange(status: StockStatus, maximum: Int, holding: Int, range: ClosedRange<Int>?) {
        #expect(status.quantityRange(maximum: maximum, holding: holding) == range)
    }
}
