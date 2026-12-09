import NamusKitCore

// The person's storefront: learned at start, and sent to readers each time it changes, so the app loads products and
// prices again.
extension PurchaseCenter {
    // MARK: Storefront

    /// The person's storefront as the marketplace last reported it while started; nil before that, or when the
    /// marketplace can't tell.
    public var storefront: MarketplaceStorefront? { reportedStorefront }

    /// The storefront now, once it's known, then again each time it changes, for as long as the caller reads them.
    ///
    /// Load the products again on each change: their prices, currency and whether they're sold at all belong to the
    /// storefront they were loaded in. Each call returns a new sequence. Changes are heard while started.
    public func storefrontUpdates() -> AsyncStream<MarketplaceStorefront> {
        let stream = storefrontReaders.add(startingWith: reportedStorefront) { [weak self] reader in
            Task { await self?.removeStorefrontReader(reader) }
        }
        log.debug("Started a stream of storefronts: \(storefrontReaders.count) open")
        return stream
    }

    /// Takes a storefront the marketplace reported, passing it on when it's new.
    func receive(_ storefront: MarketplaceStorefront) {
        guard storefront != reportedStorefront else {
            log.debug("The marketplace reported the same storefront again: no change")
            return
        }
        if reportedStorefront == nil {
            log.debug("Learned the person's storefront")
        } else {
            log.notice("The storefront changed: products and prices need loading again")
        }
        reportedStorefront = storefront
        storefrontReaders.send(storefront)
    }

    private func removeStorefrontReader(_ reader: Int) {
        storefrontReaders.remove(reader)
        log.debug("A stream of storefronts ended: \(storefrontReaders.count) open")
    }
}
