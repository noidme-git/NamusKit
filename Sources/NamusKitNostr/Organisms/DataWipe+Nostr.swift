import Foundation
import NamusKitCore

extension DataWipe.Step {
    /// A withdraw step that takes down, on the relays, what a person posted: it signs a deletion (NIP-09) of what
    /// `posted` names through `signer`, and sends it to every relay `posted` names for it.
    ///
    /// Each relay is sent one deletion that names only what it took, so no relay learns of a post it never had; relays
    /// that took the same posts are sent the same deletion.
    ///
    /// - Parameters:
    ///   - id: The step's ID; "nostr.deletion" by default.
    ///   - posted: What the person posted, each with every relay it was posted to.
    ///   - relays: Where the deletions are published, such as the app's ``RelayPool``.
    ///   - signer: The person's signer, the author of what `posted` names.
    ///   - journal: Where the step keeps the deletions it made until the relays have them.
    ///   - timeLimit: How long the wipe waits for the step; 30 seconds by default.
    ///   - now: The date a deletion is made at.
    ///   - log: Where the step writes what it sends, under "nostr.data-wipe".
    /// - Returns: A step in the ``DataWipe/Phase/withdraw`` phase.
    public static func nostrDeletion(
        _ id: String = "nostr.deletion",
        of posted: @escaping @Sendable () async throws -> [DeletionTarget: Set<URL>],
        relays: any RelayService,
        signer: any NostrSigner,
        journal: any KeyValueStore,
        timeLimit: Duration? = .seconds(30),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) -> Self {
        let withdrawal = RelayWithdrawal(relays: relays, signer: signer, now: now, log: log)
        return Self(id, phase: .withdraw, timeLimit: timeLimit) {
            let author = signer.publicKey
            try await withdrawal.send(RelayWithdrawal.Request.deletions(of: try await posted(), by: author))
        }
    }
}

/// What a withdraw step sends: requests signed through the person's signer, each published to its relays.
struct RelayWithdrawal: Sendable {
    /// A request to send: the event, made for a date, and the relays it goes to.
    struct Request: Sendable {
        /// The relays to send it to.
        let relays: Set<URL>
        /// The request, unsigned, made at a date.
        let make: @Sendable (Date) throws(NostrError) -> UnsignedEvent

        /// One deletion for each set of targets some relays took, naming them in a fixed order, so the same targets
        /// make the same deletion at a date, for the relays that took them.
        static func deletions(of posted: [DeletionTarget: Set<URL>], by author: PublicKey) -> [Self] {
            var held: [URL: Set<DeletionTarget>] = [:]
            for (target, urls) in posted {
                for url in urls {
                    held[url, default: []].insert(target)
                }
            }
            var relaysHolding: [Set<DeletionTarget>: Set<URL>] = [:]
            for (url, targets) in held {
                relaysHolding[targets, default: []].insert(url)
            }
            return relaysHolding.map { targets, urls in
                var events: [Event.ID: Event.Kind] = [:]
                var addresses: [Event.Address] = []
                for target in targets {
                    switch target {
                    case .event(let id, let kind): events[id] = kind
                    case .address(let address): addresses.append(address)
                    }
                }
                let ids = events.keys.sorted { $0.hexEncodedString() < $1.hexEncodedString() }
                let kinds = Set(events.values)
                let sortedAddresses = addresses.sorted { $0.tagValue < $1.tagValue }
                return Self(relays: urls) { date throws(NostrError) in
                    try UnsignedEvent.deletion(
                        of: ids, kinds: kinds, addresses: sortedAddresses, by: author, createdAt: date
                    )
                }
            }
        }
    }

    let relays: any RelayService
    let signer: any NostrSigner
    let now: @Sendable () -> Date
    let log: Log

    init(relays: any RelayService, signer: any NostrSigner, now: @escaping @Sendable () -> Date, log: Log) {
        self.relays = relays
        self.signer = signer
        self.now = now
        var log = log
        log.category = "nostr.data-wipe"
        self.log = log
    }

    /// Signs each of `requests` and publishes it to each of its relays.
    func send(_ requests: [Request]) async throws {
        for request in requests {
            let event = try await request.make(now()).signed(by: signer)
            await withTaskGroup(of: Void.self) { group in
                for url in request.relays {
                    group.addTask { [relays] in
                        let plan = PublishPlan(relays: [url], acceptance: .these([url]), priority: .high)
                        _ = await relays.publish(event, plan: plan)
                    }
                }
            }
        }
    }
}
