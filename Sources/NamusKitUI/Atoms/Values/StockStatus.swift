/// Whether something can be bought now, as the app knows it.
///
/// The kit shows only what the app passes in: it never makes up a low stock count to hurry people, and a count of
/// none or less reads as out of stock.
///
/// ```swift
/// StockStatus.limited(remaining: 3) // "Only 3 left"
/// ```
public enum StockStatus: Sendable, Hashable {
    /// In stock, with no count to show.
    case inStock
    /// In stock with only `remaining` left; none or less counts as ``outOfStock``.
    case limited(remaining: Int)
    /// Sold out everywhere.
    case outOfStock
    /// In stock, but not sold or delivered where the person is.
    case unavailableHere

    /// Whether the person can buy it now.
    public var isAvailable: Bool {
        switch resolved {
        case .inStock, .limited: true
        case .outOfStock, .unavailableHere: false
        }
    }

    /// The status the views show: ``outOfStock`` for a limited stock with none left, and the status itself otherwise.
    var resolved: StockStatus {
        if case .limited(let remaining) = self, remaining <= 0 {
            return .outOfStock
        }
        return self
    }
}
