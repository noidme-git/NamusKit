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
}
