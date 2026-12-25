import Foundation
import NamusKitCore

extension RelayPool {
    /// What the relay with `url` publishes about itself (NIP-11), read through the pool's fetcher, which keeps each
    /// answer for its lifetime.
    ///
    /// The pool reads each relay's information as it starts, and as a relay is added to a started pool; this waits for
    /// that read when it's under way, or reads it now. The pool keeps to what the answer publishes as it publishes.
    ///
    /// - Returns: The relay's information, or `nil` when the pool has no relay with `url`, was made without a fetcher,
    ///   or couldn't read it, which the fetcher logs.
    public func information(for url: URL) async -> RelayInformation? {
        guard relay(for: url) != nil, let read = readInformation(of: url) else { return nil }
        return await read.value
    }

    /// Waits for what the pool's relays among `urls`, or all of them for `nil`, publish about themselves, those the
    /// pool doesn't know yet: for the reads under way, or new ones, at most ``Configuration/storedEventsTimeout`` in
    /// all, and no longer once the task is cancelled. Then the pool decides from what it knows: a relay whose
    /// information didn't come counts as one that publishes nothing, while its read goes on for the decisions after.
    func settleInformation(among urls: Set<URL>?) async {
        let urls = members.map(\.url).filter { urls?.contains($0) ?? true }
        let reads = urls.filter { knownInformation[$0] == nil }.compactMap { readInformation(of: $0) }
        guard !reads.isEmpty else { return }
        do throws(Deadline.Ending) {
            try await Deadline.run(
                within: configuration.storedEventsTimeout,
                on: stopwatch,
                orThrow: { $0 },
                { () async throws(Deadline.Ending) in
                    for read in reads {
                        _ = await read.value
                    }
                }
            )
        } catch {
            guard error == .timedOut else { return }
            let unknown = urls.count(where: { knownInformation[$0] == nil })
            log.notice("""
                Went on without the information of \(unknown) of \(urls.count) relay(s): it didn't come in time
                """)
        }
    }

    /// The limits the relay with `url` publishes, as the pool has read them, or ``RelayLimits/conservative`` when it
    /// hasn't; and how far the relay's clock is from the device's, zero when unknown.
    func publishedLimits(of url: URL) -> (limits: RelayLimits, clockOffset: Duration) {
        let information = knownInformation[url]
        return (information?.limits ?? .conservative, information?.clockOffset ?? .zero)
    }

    /// Starts reading what `relay` publishes about itself, as the pool starts it. A relay whose information the pool
    /// hasn't read judges no end of stored events until the read ends: one that comes meanwhile waits for its limits,
    /// so a cursor never moves on by limits the relay may not keep to, and no request waits.
    func startReadingInformation(of relay: Relay) async {
        guard informationFetcher != nil else { return }
        if knownInformation[relay.url] == nil {
            await relay.expectPublishedLimits()
        }
        readInformation(of: relay.url)
    }

    /// Starts reading the information of the relay with `url`, unless a read is under way, and returns the read; `nil`
    /// without a fetcher.
    @discardableResult
    func readInformation(of url: URL) -> Task<RelayInformation?, Never>? {
        guard let informationFetcher else { return nil }
        if let read = informationReads[url] {
            return read
        }
        let read = Task { [weak self] in
            let information = try? await informationFetcher.information(for: url)
            await self?.keep(information, of: url)
            return information
        }
        informationReads[url] = read
        return read
    }

    /// Keeps what a read of the relay with `url` gave, unless the read was stopped, and has the relay keep to the
    /// limits it publishes from then on, as its ends of stored events and its writes go: those the read gave, or, when
    /// it gave none, those of an earlier read, or conservative ones. Called from the read's own task, which every way
    /// of ending a read cancels before it lets another start.
    private func keep(_ information: RelayInformation?, of url: URL) async {
        guard !Task.isCancelled else { return }
        informationReads[url] = nil
        if let information {
            knownInformation[url] = information
            log.debug("Keeping to \(redacted: url.absoluteString)'s published limits")
        }
        await relay(for: url)?.keep(to: publishedLimits(of: url).limits)
    }

    /// Stops reading the information of the relay with `url`, and forgets what was read.
    func forgetInformation(of url: URL) {
        informationReads.removeValue(forKey: url)?.cancel()
        knownInformation[url] = nil
    }

    /// Stops every read of relays' information under way, keeping what was read.
    func stopReadingInformation() {
        for read in informationReads.values {
            read.cancel()
        }
        informationReads = [:]
    }
}
