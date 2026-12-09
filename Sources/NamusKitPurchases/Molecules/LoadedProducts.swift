/// The products a marketplace loaded, each with the storefront it was loaded in, so one loaded in another storefront
/// than the current one, whose price and availability no longer hold, is loaded again before it's bought.
///
/// The storefront goes with each product rather than with the whole set, so the check holds whoever listens for
/// storefront changes, and whenever a load and a change cross.
struct LoadedProducts<Item: Identifiable & Sendable>: Sendable where Item.ID == String {
    /// What's known of a product.
    enum Lookup {
        /// Loaded in the storefront asked about: buy it as it is.
        case loaded(Item)
        /// Never loaded: load it first.
        case notLoaded
        /// Loaded in another storefront: load it again first.
        case loadedInAnotherStorefront
    }

    private struct Entry: Sendable {
        var item: Item
        var storefrontID: String?
    }

    private var entries: [String: Entry] = [:]

    /// What's known of the product with the identifier, for buying it in the storefront given.
    ///
    /// - Parameters:
    ///   - id: The product's identifier.
    ///   - storefrontID: The current storefront's identifier; nil when it isn't known, which matches only products
    ///     loaded while it wasn't known either.
    func lookUp(_ id: String, in storefrontID: String?) -> Lookup {
        guard let entry = entries[id] else { return .notLoaded }
        return entry.storefrontID == storefrontID ? .loaded(entry.item) : .loadedInAnotherStorefront
    }

    /// Keeps products loaded in a storefront, replacing what was kept for each.
    ///
    /// - Parameters:
    ///   - items: The products loaded.
    ///   - storefrontID: The storefront that was current when the load began, so a change while it ran has them
    ///     loaded again before they're bought.
    mutating func save(_ items: [Item], loadedIn storefrontID: String?) {
        for item in items {
            entries[item.id] = Entry(item: item, storefrontID: storefrontID)
        }
    }
}
