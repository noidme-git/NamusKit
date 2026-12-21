import Foundation
import Testing
@testable import NamusKitUI

struct StockStatusTests {
    /// Sunday, 3 January 2027, 12:00 UTC: the day something goes on sale, or ships.
    static let day = Date(timeIntervalSince1970: 1_798_977_600)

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

    @Test("A pre-order can be bought now, with its day or without, and what isn't on sale yet can't", arguments: [
        (StockStatus.preOrder(shipsOn: nil), true),
        (.preOrder(shipsOn: StockStatusTests.day), true),
        (.comingSoon(on: nil), false),
        (.comingSoon(on: StockStatusTests.day), false)
    ])
    func stillToCome(status: StockStatus, isAvailable: Bool) {
        #expect(status.isAvailable == isAvailable)
    }

    @Test("A limited stock with none left shows as out of stock, and every other status as it is", arguments: [
        (StockStatus.limited(remaining: 0), StockStatus.outOfStock),
        (.limited(remaining: -1), .outOfStock),
        (.limited(remaining: 2), .limited(remaining: 2)),
        (.inStock, .inStock),
        (.outOfStock, .outOfStock),
        (.unavailableHere, .unavailableHere),
        (.comingSoon(on: StockStatusTests.day), .comingSoon(on: StockStatusTests.day)),
        (.preOrder(shipsOn: nil), .preOrder(shipsOn: nil))
    ])
    func resolved(status: StockStatus, shown: StockStatus) {
        #expect(status.resolved == shown)
    }

    @Test("Two statuses still to come differ by their day, and by whether they can be bought")
    func days() {
        #expect(StockStatus.preOrder(shipsOn: Self.day) != .preOrder(shipsOn: nil))
        #expect(StockStatus.preOrder(shipsOn: Self.day) != .preOrder(shipsOn: Self.day.addingTimeInterval(86_400)))
        #expect(StockStatus.comingSoon(on: Self.day) != .preOrder(shipsOn: Self.day))
    }
}
