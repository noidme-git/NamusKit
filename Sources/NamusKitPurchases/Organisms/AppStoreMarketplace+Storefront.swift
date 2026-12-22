import NamusKitCore
import StoreKit

// The storefront, as StoreKit reports it. It keeps no state: each loaded product carries the storefront it was loaded
// in, which a purchase checks.
extension AppStoreMarketplace {
    // MARK: Storefront

    /// The current storefront, then each one StoreKit reports.
    public func storefrontUpdates() -> AsyncStream<MarketplaceStorefront> {
        log.debug("Listening to StoreKit's storefront updates")
        let log = log
        return AsyncStream { continuation in
            let task = Task {
                if let current = await Storefront.current {
                    continuation.yield(MarketplaceStorefront(current))
                }
                for await storefront in Storefront.updates {
                    continuation.yield(MarketplaceStorefront(storefront))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                log.debug("Stopped listening to StoreKit's storefront updates")
            }
        }
    }
}
