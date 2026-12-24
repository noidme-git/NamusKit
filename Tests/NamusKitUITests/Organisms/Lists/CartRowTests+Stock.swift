import NamusKitCore
import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// A line still to come: a pre-order, which can be bought now, and one not on sale yet, which can't.
extension CartRowTests {
    @Test("A pre-order's quantity runs as an item in stock does; one not on sale yet has none, and its warning says so")
    func stillToCome() {
        var line = Self.soldOut
        line.stock = .preOrder(shipsOn: StockStatusTests.day)
        #expect(
            line.stock.quantityRange(maximum: line.maximumQuantity) == 1...10,
            "it can be ordered now, up to the default limit"
        )
        line.stock = .comingSoon(on: StockStatusTests.day)
        #expect(line.stock.quantityRange(maximum: line.maximumQuantity) == nil, "it can't be bought yet")
        let log = ComponentLog()
        CartRowLook.shown(line, events: CartRowEvents(log: log.log))
        #expect(log.written == [Written(.warning, "outOfStockShown status=comingSoon")])
        line.stock = .preOrder(shipsOn: nil)
        CartRowLook.shown(line, events: CartRowEvents(log: log.log))
        #expect(log.written.count == 1, "a pre-order can be bought, so it warns of nothing")
    }
}
