/// The storefront a person buys in: the country or region whose catalogue, prices and currency the marketplace shows
/// them.
///
/// It can change while the app runs, as when the person moves their account to another country. Products and prices
/// loaded before then no longer hold, so load them again when ``PurchaseCenter/storefrontUpdates()`` reports a change:
///
/// ```swift
/// for await _ in await purchaseCenter.storefrontUpdates() {
///     products = try await purchaseCenter.products(for: productIDs)
/// }
/// ```
public struct MarketplaceStorefront: Sendable, Hashable, Identifiable {
    /// The marketplace's identifier for the storefront.
    public var id: String
    /// The storefront's country or region, as an ISO 3166-1 alpha-3 code such as "USA" or "IND".
    public var countryCode: String

    /// Creates a storefront, as a marketplace reports it.
    ///
    /// - Parameters:
    ///   - id: The marketplace's identifier for the storefront.
    ///   - countryCode: The storefront's ISO 3166-1 alpha-3 country or region code.
    public init(id: String, countryCode: String) {
        self.id = id
        self.countryCode = countryCode
    }
}
