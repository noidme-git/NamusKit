import NamusKitCore

// The requests a purchase center passes on to the marketplace, adding little of its own: subscription states,
// restoring, refunds and offer codes.
extension PurchaseCenter {
    /// The person's subscription in a subscription group, or nil when they've never had one there.
    ///
    /// When the person has more than one in the group, such as their own and one shared by family, it's the one
    /// with the most access, then the one whose period ends last. Subscriptions whose signatures don't verify are
    /// left out.
    ///
    /// - Parameter groupID: The subscription group's identifier.
    /// - Returns: The subscription, with its state and renewal details.
    public func subscription(inGroup groupID: String) async throws(PurchaseError) -> GroupSubscription? {
        let subscriptions = try await marketplace.subscriptions(inGroup: groupID)
        var best: GroupSubscription?
        for subscription in subscriptions {
            guard case .verified(let subscription) = subscription else {
                log.warning("Left out a subscription in \(public: groupID): failed verification")
                continue
            }
            if best.map({ subscription.ranksAbove($0) }) ?? true {
                best = subscription
            }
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
        do {
            try await marketplace.sync()
        } catch {
            log.warning("Couldn't restore purchases: \(error)")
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
        do {
            let outcome = try await marketplace.requestRefund(for: purchase)
            log.info("Refund request for purchase \(redacted: purchase.id) sent: \(outcome == .submitted)")
            return outcome
        } catch {
            log.warning("Couldn't request a refund for purchase \(redacted: purchase.id): \(error)")
            throw error
        }
    }

    /// Shows the marketplace's sheet for redeeming an offer code.
    ///
    /// A redeemed code arrives as a purchase, handled and added to the entitlements once ``start()`` has been
    /// called.
    public func redeemOfferCode() async throws(PurchaseError) {
        do {
            try await marketplace.redeemOfferCode()
        } catch {
            log.warning("Couldn't show the offer code sheet: \(error)")
            throw error
        }
    }
}
