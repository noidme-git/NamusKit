import Foundation
import NamusKitCore

// What the person is entitled to: read from the marketplace, sent to subscribers as it changes, and read again as
// subscription periods end.
extension PurchaseCenter {
    // MARK: Entitlements

    /// What the person has access to now: the entitlements last read from the marketplace, without the
    /// subscriptions whose period has ended since.
    public var entitlements: Entitlements {
        reported.removingExpired(readAt: readDate, at: now())
    }

    /// The entitlements now, then again each time they change, for as long as the caller reads them.
    ///
    /// Each call returns a new sequence. A reader that falls behind gets the newest entitlements, skipping those in
    /// between.
    public func entitlementUpdates() -> AsyncStream<Entitlements> {
        let (stream, continuation) = AsyncStream.makeStream(of: Entitlements.self, bufferingPolicy: .bufferingNewest(1))
        subscriberCount += 1
        let id = subscriberCount
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        continuation.yield(entitlements)
        log.debug("Started a stream of entitlements: \(subscribers.count) open")
        return stream
    }

    /// Reads the entitlements from the marketplace again.
    ///
    /// They're read at ``start()``, after each purchase and restore, whenever a purchase arrives, and, while
    /// started, when a subscription period ends. The marketplace alone knows when a billing grace period ends, so
    /// read them again when the app returns to the foreground.
    public func refreshEntitlements() async {
        refreshCount += 1
        let refresh = refreshCount
        // Read in a task of its own, so a caller's cancellation can't cut the read short and drop entitlements.
        let current = await Task { [marketplace] in await marketplace.currentEntitlements() }.value
        guard refresh > appliedRefresh else {
            log.debug("A newer read of the entitlements came first: this one is dropped")
            return
        }
        appliedRefresh = refresh
        var verified: [Purchase] = []
        for entitlement in current {
            switch entitlement {
            case .verified(let purchase):
                verified.append(purchase)
            case .unverified(let purchase):
                log.warning(
                    "Left out purchase \(redacted: purchase.id) of \(redacted: purchase.productID): unverified"
                )
            }
        }
        log.info("Read the entitlements: \(verified.count) verified of \(current.count)")
        reported = Entitlements(purchases: verified)
        readDate = now()
        publish()
        watchForExpiry()
    }

    // MARK: Entitlements over time

    private func publish() {
        let current = entitlements
        guard current != published else { return }
        published = current
        log.debug("The entitlements changed: \(current.purchases.count) products")
        for subscriber in subscribers.values {
            subscriber.yield(current)
        }
    }

    /// While started, waits until the next subscription period that was running at the last read ends, then reads
    /// the entitlements again: the marketplace says whether the subscription renewed, entered a grace period or
    /// ended. Replaces the wait set by the read before.
    private func watchForExpiry() {
        expiryWatch?.cancel()
        expiryWatch = nil
        guard isStarted, let expiration = reported.nextExpiration(after: readDate) else { return }
        let delay = Duration.seconds(max(0, expiration.timeIntervalSince(now())))
        log.debug("Watching for the next subscription period to end")
        expiryWatch = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            await self?.subscriptionPeriodEnded()
        }
    }

    private func subscriptionPeriodEnded() async {
        log.debug("A subscription period ended: reading the entitlements again")
        await refreshEntitlements()
    }

    private func removeSubscriber(_ id: Int) {
        subscribers[id] = nil
        log.debug("A stream of entitlements ended: \(subscribers.count) open")
    }
}
