import NamusKitCore

// How a verified purchase reaches the app: each report goes to `handle` as an event, then is finished, once per state
// of the purchase while the center lives, and the reports of one purchase one at a time.
extension PurchaseCenter {
    // MARK: Handling purchases

    func receive(_ update: Verification<Purchase>) async {
        switch update {
        case .verified(let purchase):
            log.info("Purchase \(redacted: purchase.id) of \(redacted: purchase.productID) arrived")
            await handleAndFinish(purchase)
        case .unverified(let purchase):
            log.warning("Ignored purchase \(redacted: purchase.id) of \(redacted: purchase.productID): unverified")
        }
        await refreshEntitlements()
    }

    func handleUnfinished() async {
        let purchases = await marketplace.unfinishedPurchases()
        log.debug("Found \(purchases.count) unfinished purchases")
        for unfinished in purchases {
            switch unfinished {
            case .verified(let purchase):
                await handleAndFinish(purchase)
            case .unverified(let purchase):
                log.warning("Left purchase \(redacted: purchase.id) unfinished: failed verification")
            }
        }
    }

    /// Sends a verified purchase's event to `handle`, then finishes it. A purchase being handled now waits for that
    /// to end, and tries again when it ended unhandled; one whose state was already handled is skipped, so a refund
    /// and its reversal each go once.
    func handleAndFinish(_ purchase: Purchase) async {
        let isRevocation = purchase.revocationDate != nil
        // An attempt that fails leaves the event for the next report, and this report may be that one: a restore
        // that arrives while `handle` is throwing must not end without its own attempt. Reports of one purchase are
        // handled one at a time, so its refund never overtakes its purchase.
        while let running = handling[purchase.id] {
            log.debug("Purchase \(redacted: purchase.id) is being handled already: waiting for that")
            await running.value
        }
        let lastHandled = handledRevocations[purchase.id]
        guard lastHandled != isRevocation else {
            log.debug("Purchase \(redacted: purchase.id) was handled already: skipped")
            return
        }
        if lastHandled == true {
            log.info("The refund of purchase \(redacted: purchase.id) was reversed")
        }
        // A task of its own, so a second report of the purchase can wait for it, and a caller's cancellation can't
        // stop it between handling and finishing.
        let running = Task { await self.runHandling(purchase) }
        handling[purchase.id] = running
        await running.value
    }

    /// Handles and finishes one event, then clears its entry in `handling` before the task ends, so whoever waited
    /// for it finds either the event handled or nothing running, never an attempt that has already ended.
    private func runHandling(_ purchase: Purchase) async {
        defer { handling[purchase.id] = nil }
        if let event = PurchaseEvent(purchase) {
            do {
                try await handle(event)
            } catch {
                log.error("Couldn't handle purchase \(redacted: purchase.id), left unfinished: \(error)")
                return
            }
            log.debug("Handled purchase \(redacted: purchase.id): \(public: event.logName)")
        } else {
            log.debug("Purchase \(redacted: purchase.id) was upgraded: nothing to handle")
        }
        await marketplace.finish(purchase)
        handledRevocations[purchase.id] = purchase.revocationDate != nil
        log.info("Finished purchase \(redacted: purchase.id)")
    }
}
