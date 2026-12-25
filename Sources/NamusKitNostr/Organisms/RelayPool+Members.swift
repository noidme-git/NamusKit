import Foundation
import NamusKitCore

// The pool's members: adding, replacing and removing relays, and following each started one's health.
extension RelayPool {
    /// A subscription merged across relays: the token of the subscribe call that made it, the task merging it, and
    /// each relay's own subscription, by the relay's URL.
    struct OpenMerge {
        let token: UInt64
        let task: Task<Void, Never>
        let sources: [(URL, Subscription)]
    }

    /// Adds a relay, replacing and stopping any with the same URL, and starts it if the pool is started.
    ///
    /// Subscriptions already open stay on the relays they were opened on: the new relay isn't subscribed, and a
    /// replaced one's part of each closes, as ``remove(_:)`` closes it.
    public func add(_ relay: Relay) async {
        await beginChange()
        defer { endChange() }
        let replaced = takeMember(relay.url)
        members.append(relay)
        log.notice("\(public: replaced == nil ? "Added" : "Replaced") the relay \(redacted: relay.url.absoluteString)")
        if let replaced {
            await release(replaced)
        }
        if isStarted {
            followHealth(of: relay)
            await startReadingInformation(of: relay)
            await relay.start()
        }
    }

    /// Removes and stops the relay with `url`, if the pool has one.
    ///
    /// The pool's subscriptions on it close first: each merged subscription's reader is told it closed, with
    /// ``SubscriptionUpdate/closed(_:relay:)``, and the end of stored events no longer waits for it.
    public func remove(_ url: URL) async {
        await beginChange()
        defer { endChange() }
        guard let removed = takeMember(url) else {
            log.debug("No relay \(redacted: url.absoluteString) to remove")
            return
        }
        log.notice("Removed the relay \(redacted: url.absoluteString)")
        await release(removed)
    }

    /// Closes the pool's subscriptions on `relay`, which left the pool, so no merged subscription waits for it, and
    /// stops it.
    private func release(_ relay: Relay) async {
        let sources = merges.values.flatMap { merge in
            merge.sources.compactMap { url, source in url == relay.url ? source : nil }
        }
        if !sources.isEmpty {
            let url = relay.url.absoluteString
            log.debug("Closing \(sources.count) subscription(s) on \(redacted: url), which left the pool")
        }
        for source in sources {
            await relay.unsubscribe(source)
        }
        await relay.stop()
    }

    /// Removes the relay with `url` from the members, with what the pool read of its information, and returns it.
    private func takeMember(_ url: URL) -> Relay? {
        guard let index = members.firstIndex(where: { $0.url == url }) else { return nil }
        forgetInformation(of: url)
        healthFollowers.removeValue(forKey: url)?.cancel()
        return members.remove(at: index)
    }

    /// Follows `relay`'s connection for its health, from its state now, when the pool keeps its relays' health.
    func followHealth(of relay: Relay) {
        guard let health, healthFollowers[relay.url] == nil else { return }
        healthFollowers[relay.url] = health.follow(relay.stateUpdates(), of: relay.url)
    }
}
