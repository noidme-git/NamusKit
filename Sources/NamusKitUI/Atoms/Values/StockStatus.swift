import Foundation

/// Whether something can be bought now, as the app knows it.
///
/// The kit shows only what the app passes in: it never makes up a low stock count to hurry people, and a count of
/// none or less reads as out of stock. A day still to come, when something goes on sale or ships, is the app's real
/// one, or none.
///
/// ```swift
/// StockStatus.limited(remaining: 3)            // "Only 3 left"
/// StockStatus.preOrder(shipsOn: release.date)  // "Pre-order", "Ships 3 Jan"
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
    /// Not on sale yet, so it can't be ordered; `on` is the day it goes on sale, where the app knows it.
    case comingSoon(on: Date?) // swiftlint:disable:this identifier_name - coming soon on a day, read best
    /// Not out yet, but it can be ordered now; `shipsOn` is the day it ships, where the app knows it.
    case preOrder(shipsOn: Date?)

    /// Whether the person can buy it now: in stock here, or to order ahead.
    public var isAvailable: Bool {
        switch resolved {
        case .inStock, .limited, .preOrder: true
        case .outOfStock, .unavailableHere, .comingSoon: false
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
