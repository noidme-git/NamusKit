// The App Store's current entitlements hold only the latest purchase of each non-renewing subscription, and none when
// that one was refunded, so a person who bought a pass again while an earlier one still ran would lose the time left
// on it. The marketplace reads the rest from the transaction history, no more of it than it must, and merges them here.

/// Which part of the transaction history a marketplace reads for the non-renewing subscriptions: the whole of it only
/// while those it has met may not name every one there.
///
/// That is at its first read, and at the first that begins after a sync, which may bring purchases it never met.
/// Otherwise it reads only the histories of the non-renewing subscriptions it has met: as it reads, as they're bought,
/// and as they arrive as transaction updates. A purchase of one it never met, such as one made on another device while
/// nothing listened for updates and refunded before a read, counts again from the next whole read.
struct NonRenewingHistory: Sendable {
    /// The part of the history a read reads.
    enum Part: Hashable, Sendable {
        /// The whole history. `syncs` is how many syncs had been noted when the read began, so a read that a sync
        /// overtook doesn't count as whole.
        case whole(syncs: Int)
        /// Only the histories of these non-renewing subscriptions, by product identifier.
        case subscriptions(Set<String>)
    }

    private var productIDs: Set<String> = []
    private var syncs = 0
    /// How many syncs had been noted when the latest whole read to finish began; nil until one has finished.
    private var syncsBeforeWholeRead: Int?

    /// The part of the history the next read reads.
    var partToRead: Part {
        syncsBeforeWholeRead == syncs ? .subscriptions(productIDs) : .whole(syncs: syncs)
    }

    /// Notes a purchase the marketplace met: when it's of a non-renewing subscription, that subscription's history is
    /// read from now on.
    mutating func note(_ purchase: Purchase) {
        guard purchase.productKind == .nonRenewingSubscription else { return }
        productIDs.insert(purchase.productID)
    }

    /// Notes that a read of `part` finished: a whole one that began after the latest sync met every non-renewing
    /// subscription in the history.
    mutating func finishRead(of part: Part) {
        guard case .whole(let syncsBefore) = part else { return }
        syncsBeforeWholeRead = max(syncsBeforeWholeRead ?? syncsBefore, syncsBefore)
    }

    /// Notes a sync with the marketplace, which may bring purchases it never met, so the next read reads the whole
    /// history.
    mutating func noteSync() {
        syncs += 1
    }
}

extension Array where Element == Verification<Purchase> {
    /// These entitlements with their non-renewing subscriptions replaced by every one that stands, here or in
    /// `history`: once each, without those refunded or revoked, oldest first after the other entitlements, which keep
    /// their order.
    ///
    /// - Parameter history: Purchases of non-renewing subscriptions from the transaction history, verified or not.
    func mergingNonRenewingPurchases(from history: [Verification<Purchase>]) -> [Verification<Purchase>] {
        let isNonRenewing = { (entitlement: Verification<Purchase>) in
            entitlement.unsafeValue.productKind == .nonRenewingSubscription
        }
        var seen: Set<UInt64> = []
        let nonRenewing = (filter(isNonRenewing) + history.filter(isNonRenewing))
            .filter { $0.unsafeValue.revocationDate == nil && seen.insert($0.unsafeValue.id).inserted }
            .sorted { first, second in
                (first.unsafeValue.purchaseDate, first.unsafeValue.id)
                    < (second.unsafeValue.purchaseDate, second.unsafeValue.id)
            }
        return filter { !isNonRenewing($0) } + nonRenewing
    }
}
