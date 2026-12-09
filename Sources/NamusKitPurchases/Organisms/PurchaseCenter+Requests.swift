import NamusKitCore

// The requests a purchase center passes on to the marketplace, adding little of its own: products, whether payments
// are allowed, subscription states, restoring, refunds and offer codes.
extension PurchaseCenter {
    // MARK: Products

    /// Whether the person can make payments on this device. When they can't, such as under Screen Time, hide or
    /// disable the buy buttons instead of letting a purchase fail.
    public var canMakePayments: Bool {
        get async {
            let canMakePayments = await marketplace.canMakePayments
            log.debug("Payments allowed on this device: \(canMakePayments)")
            return canMakePayments
        }
    }

    /// The products with the given identifiers, in the order asked for, once each, leaving out those not sold in the
    /// person's storefront.
    ///
    /// - Parameter ids: The products' identifiers.
    /// - Returns: The products found, with names and prices for the person's storefront.
    public func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        var seen: Set<String> = []
        let unique = ids.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else {
            log.debug("Asked for no products: none loaded")
            return []
        }
        let found: [MarketplaceProduct]
        do {
            found = try await marketplace.products(for: unique)
        } catch {
            log.write("Couldn't load \(unique.count) products: \(error)", at: error.logLevel)
            throw error
        }
        let byID = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let products = unique.compactMap { byID[$0] }
        if products.count < unique.count {
            log.notice("Found \(products.count) of \(unique.count) products: the rest aren't sold here")
        } else {
            log.info("Loaded \(products.count) products")
        }
        return products
    }

    // MARK: Subscriptions, restoring, refunds and offer codes

    /// The person's subscription in a subscription group, or nil when they've never had one there.
    ///
    /// When the person has more than one in the group, such as their own and one shared by family, it's the one
    /// with the most access, then the one whose period ends last. Subscriptions whose signatures don't verify are
    /// left out.
    ///
    /// - Parameter groupID: The subscription group's identifier.
    /// - Returns: The subscription, with its state and renewal details.
    public func subscription(inGroup groupID: String) async throws(PurchaseError) -> GroupSubscription? {
        let subscriptions: [Verification<GroupSubscription>]
        do {
            subscriptions = try await marketplace.subscriptions(inGroup: groupID)
        } catch {
            log.write("Couldn't read the subscriptions in group \(redacted: groupID): \(error)", at: error.logLevel)
            throw error
        }
        var best: GroupSubscription?
        for subscription in subscriptions {
            guard case .verified(let subscription) = subscription else {
                log.warning("Left out a subscription in group \(redacted: groupID): failed verification")
                continue
            }
            if best.map({ subscription.ranksAbove($0) }) ?? true {
                best = subscription
            }
        }
        if let best {
            log.debug("""
                Read \(subscriptions.count) subscriptions in group \(redacted: groupID): the best is \
                \(public: best.state.logName)
                """)
        } else {
            log.debug("Read \(subscriptions.count) subscriptions in group \(redacted: groupID): none verified")
        }
        return best
    }

    /// Brings the person's purchases up to date with the marketplace, handles any left unfinished, and reads the
    /// entitlements again.
    ///
    /// Purchases normally stay current without it. Offer it as a Restore Purchases button, and call it only when the
    /// person taps it: the marketplace may ask them to sign in.
    ///
    /// - Throws: ``PurchaseError/cancelled`` when the person closes the sign-in sheet, or why the marketplace couldn't
    ///   be brought up to date.
    public func restore() async throws(PurchaseError) {
        log.info("Asked to restore purchases")
        do {
            try await marketplace.sync()
        } catch {
            log.write("Couldn't restore purchases: \(error)", at: error.logLevel)
            throw error
        }
        log.info("Restored purchases")
        await handleUnfinished()
        await refreshEntitlements()
    }

    /// Shows the marketplace's sheet for asking for a refund of a purchase.
    ///
    /// The marketplace decides later. A refund arrives as a ``PurchaseEvent/revoked(_:)`` event, and the purchase
    /// leaves ``entitlements``.
    ///
    /// - Parameter purchase: The purchase to refund, such as one from ``entitlements``.
    /// - Returns: Whether the person sent the request.
    public func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        log.info("Asked to request a refund for purchase \(redacted: purchase.id)")
        do {
            let outcome = try await marketplace.requestRefund(for: purchase)
            log.info("The refund request for purchase \(redacted: purchase.id) ended: \(public: outcome.logName)")
            return outcome
        } catch {
            log.write("Couldn't request a refund for purchase \(redacted: purchase.id): \(error)", at: error.logLevel)
            throw error
        }
    }

    /// Shows the marketplace's sheet for redeeming an offer code.
    ///
    /// A redeemed code arrives as a purchase, handled and added to the entitlements once ``start()`` has been
    /// called.
    public func redeemOfferCode() async throws(PurchaseError) {
        log.info("Asked to redeem an offer code")
        do {
            try await marketplace.redeemOfferCode()
        } catch {
            log.write("Couldn't show the offer code sheet: \(error)", at: error.logLevel)
            throw error
        }
        log.debug("The offer code sheet closed")
    }
}
