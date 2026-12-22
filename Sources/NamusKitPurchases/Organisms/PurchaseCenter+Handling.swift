import NamusKitCore

// How a verified purchase reaches the app: each report goes to `handle` as an event, then is finished, once per change
// of the purchase while the center lives, in the order the marketplace signed them, and the reports of one purchase
// one at a time. The marketplace counts a purchase among the entitlements whether or not it's finished, so they're
// read before a purchase is handled: what the person has never waits for `handle`, the app's own code.
extension PurchaseCenter {
    // MARK: Handling purchases

    func receive(_ update: Verification<Purchase>) async {
        switch update {
        case .verified(let purchase):
            log.info("Purchase \(redacted: purchase.id) of \(redacted: purchase.productID) arrived")
        case .unverified(let purchase):
            log.warning("Ignored purchase \(redacted: purchase.id) of \(redacted: purchase.productID): unverified")
        }
        await refreshEntitlements()
        if let purchase = update.verifiedValue {
            await handleAndFinish(purchase)
        }
    }

    /// Reads the entitlements, then handles and finishes each purchase left unfinished: how a start and a restore
    /// catch up with the marketplace.
    func catchUpWithMarketplace() async {
        await refreshEntitlements()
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
    /// to end, and tries again when it ended unhandled. A report in the state handled last, or signed before the
    /// report handled last, is skipped, so a refund and its reversal each go once, and an earlier copy of a purchase
    /// never undoes a later change.
    func handleAndFinish(_ purchase: Purchase) async {
        // An attempt that fails leaves the event for the next report, and this report may be that one: a restore
        // that arrives while `handle` is throwing must not end without its own attempt. Reports of one purchase are
        // handled one at a time, so its refund never overtakes its purchase.
        while let running = handling[purchase.id] {
            log.debug("Purchase \(redacted: purchase.id) is being handled already: waiting for that")
            await running.value
        }
        switch handled.verdict(on: purchase) {
        case .outdated:
            log.debug("Purchase \(redacted: purchase.id) was reported before the report handled last: skipped")
            return
        case .alreadyHandled:
            handled.record(purchase)
            log.debug("Purchase \(redacted: purchase.id) was handled already: skipped")
            return
        case .handle(let reversesRefund):
            if reversesRefund {
                log.info("The refund of purchase \(redacted: purchase.id) was reversed")
            }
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
        handled.record(purchase)
        log.info("Finished purchase \(redacted: purchase.id)")
    }
}
