/// The one rule for how many of something a cart may hold: what a product's card and a cart's row both step over, so
/// the same product steps alike on each.
extension StockStatus {
    /// The quantities a cart's stepper runs over for something with this stock, of which one order may hold `maximum`,
    /// while the cart holds `quantity`: from one up to `maximum`, or the stock left where that's fewer, one at least;
    /// and up to the quantity held where that's more, as when the stock fell below it, so the stepper shows what the
    /// cart holds, with its plus disabled, and only takes it down. Nil where it can't be bought now, which shows no
    /// stepper, such as something not on sale yet; a pre-order runs as something in stock does.
    ///
    /// - Used by: ``CartRow`` and ``ProductCard``.
    func quantityRange(maximum: Int, holding quantity: Int = 0) -> ClosedRange<Int>? {
        let limit: Int
        switch resolved {
        case .inStock, .preOrder: limit = maximum
        case .limited(let remaining): limit = min(maximum, remaining)
        case .outOfStock, .unavailableHere, .comingSoon: return nil
        }
        return 1...max(limit, quantity, 1)
    }
}
