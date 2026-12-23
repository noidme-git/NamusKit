/// A request to the backend to grant what a package bought, once the person has paid for it.
///
/// It's never saved, so it isn't `Codable`: its payment proof is the store's, and stays only as long as the request.
public struct PackageOrder: Sendable, Hashable {
    /// The package bought.
    public var packageID: ListingPackage.ID
    /// The listing it's for, when the package is for one listing; nil otherwise.
    public var listingID: Listing.ID?
    /// The store's proof of payment, as its signed transaction; nil when it's paid for another way. Opaque to the
    /// kit, never logged and never saved.
    public var paymentProof: String?
    /// The key the backend grants the order once under, made from the store's transaction, so an order sent again
    /// grants once.
    public var key: ListingWrite.ID

    /// Creates an order.
    ///
    /// - Parameters:
    ///   - packageID: The package bought.
    ///   - listingID: The listing it's for; nil unless the package is for one.
    ///   - paymentProof: The store's proof of payment; nil when paid another way.
    ///   - key: The key the backend grants it once under.
    public init(
        packageID: ListingPackage.ID,
        listingID: Listing.ID? = nil,
        paymentProof: String? = nil,
        key: ListingWrite.ID
    ) {
        self.packageID = packageID
        self.listingID = listingID
        self.paymentProof = paymentProof
        self.key = key
    }
}
