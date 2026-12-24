import Foundation
import NamusKitCore
import Synchronization

/// A document the operator of a service signs for the apps that use it, such as a catalogue of report reasons or of
/// listing categories: read from relays as an app's data (NIP-78, kind 30078) under an identifier, taken only from the
/// operator's pinned keys, and kept, so the newest valid copy serves when no relay answers.
///
/// Each ``load()`` asks the relays for the copies the operator's keys signed with the identifier as their `d` tag,
/// and gives the document of the newest valid one:
///
/// - A copy counts only when one of the operator's keys signed it, it's of kind 30078, its first `d` tag is the
///   identifier, and the caller's decoder takes it: the decoder decides what a valid document is. A relay's copy of
///   any other key, such as a key no longer pinned, never counts, nor does a copy kept from before.
/// - The newest copy wins, by its date, and of two with one date the one with the lower ID (NIP-01), as Core's rule for
///   the latest version says, so that rule is written once. A copy dated further ahead than that rule's clock skew
///   allows is ignored.
/// - The newest valid copy is kept in the store, signed as it came, and checked again before it's used: a newer copy
///   the decoder refuses never replaces it. When no relay answers within the time limit, the kept copy serves.
///
/// ```swift
/// let catalogue = OperatorDocumentSource(
///     identifier: "report-catalogue", operators: [operatorKey], pool: pool,
///     store: files, path: "operator-documents/report-catalogue.json"
/// ) { event in
///     try ReportCatalogue(document: Data(event.content.utf8), languages: languages, requiring: required)
/// }
/// let reasons = await catalogue.load() ?? fallback // the app's own catalogue, when no copy is valid
/// ```
///
/// Loads may overlap: each decides which copy to keep only once the relays' copies are in, against the copy kept
/// then, so an older copy never replaces a newer one another load kept meanwhile.
public actor OperatorDocumentSource<Document: Sendable> {
    /// A copy of the document: the signed event, and what the caller's decoder made of it.
    private struct Copy: Versioned {
        let event: Event
        let document: Document

        /// The key that signed it: each key's copies replace each other.
        var versionKey: PublicKey { event.author }
        /// Its ID in lowercase hex, whose order is the protocol's order of IDs.
        var versionID: String { event.id.hexEncodedString() }
        var versionAuthor: PublicKey { event.author }
        var versionDate: Date { event.createdAt }
        var versionExpirationDate: Date? { nil }
    }

    private let identifier: String
    private let operators: Set<PublicKey>
    private let pool: RelayPool
    private let relays: Set<URL>?
    private let store: any FileStore
    private let path: String
    private let timeLimit: Duration
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    private let decode: @Sendable (Event) throws -> Document

    /// Creates a source of the document `identifier` names, signed by one of `operators`.
    ///
    /// - Parameters:
    ///   - identifier: The document's `d` tag, such as "report-catalogue".
    ///   - operators: The keys that may sign it, pinned by the app: a copy signed by any other key never counts.
    ///   - pool: The relays to ask.
    ///   - relays: Which of the pool's relays to ask, such as the operator's own; every relay of the pool by default.
    ///   - store: Where the newest valid copy is kept.
    ///   - path: The path in `store` of the kept copy, such as "operator-documents/report-catalogue.json".
    ///   - timeLimit: How long a load waits for the relays before it goes on with the copies that came, and the kept
    ///     one; 10 seconds by default.
    ///   - clock: The clock the time limit is timed on.
    ///   - now: The date, which a copy's date is compared with.
    ///   - log: Where the source logs, under "nostr.operator-documents", what it read, kept and fell back to: counts,
    ///     a copy's age and error cases, never a document, a key or the identifier.
    ///   - decode: Makes the document from a copy, and throws for a copy that isn't a valid document.
    public init(
        identifier: String,
        operators: Set<PublicKey>,
        pool: RelayPool,
        relays: Set<URL>? = nil,
        store: some FileStore,
        path: String,
        timeLimit: Duration = .seconds(10),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled,
        decode: @escaping @Sendable (Event) throws -> Document
    ) {
        self.identifier = identifier
        self.operators = operators
        self.pool = pool
        self.relays = relays
        self.store = store
        self.path = path
        self.timeLimit = timeLimit
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "nostr.operator-documents"
        self.log = log
        self.decode = decode
    }

    /// The document of the newest valid copy, from the relays or kept from before; nil when there's none, so the
    /// caller uses its own fallback.
    public func load() async -> Document? {
        let received = await receive()
        let arrival = now()
        var latest = LatestVersions<Copy>()
        var valid = 0
        for event in received where isOperatorsCopy(event) {
            do {
                _ = latest.apply(.version(Copy(event: event, document: try decode(event))), at: arrival)
                valid += 1
            } catch {
                log.warning("Ignored a copy of the document its decoder refused: \(error)")
            }
        }
        log.debug("Copies of the document the relays sent: \(received.count), valid: \(valid)")
        let fromRelays = latest.versions.first
        // Read after the relays answered, with no wait before the copy is kept, so overlapping loads take turns.
        let kept = keptCopy()
        if let kept {
            _ = latest.apply(.version(kept), at: arrival)
        }
        guard let newest = latest.versions.first else {
            log.notice("No valid copy of the document, from the relays or kept")
            return nil
        }
        let age = Int(max(0, arrival.timeIntervalSince(newest.event.createdAt)))
        if newest.event.id == fromRelays?.event.id {
            log.debug("Using the relays' copy of the document, \(age) seconds old")
        } else {
            log.notice("Using the kept copy of the document, \(age) seconds old: the relays had no newer valid one")
        }
        if newest.event.id != kept?.event.id {
            keep(newest)
        }
        return newest.document
    }

    /// The copies the relays send before the end of their stored events, or before the time limit, whichever is first.
    private func receive() async -> [Event] {
        let pool = pool
        let relays = relays
        let filter = Filter(authors: operators, kinds: [.applicationData], tags: ["d": [identifier]])
        let received = ReceivedEvents()
        let collect: @Sendable () async throws(Deadline.Ending) -> Void = {
            await received.collect(filter, from: pool, on: relays)
        }
        do throws(Deadline.Ending) {
            try await Deadline.run(within: timeLimit, on: stopwatch, orThrow: { $0 }, collect)
        } catch {
            switch error {
            case .timedOut:
                log.notice("No relay answered within the time limit: going on with the copies that came")
            case .cancelled:
                log.debug("The load was cancelled before the relays answered: going on with the copies that came")
            }
        }
        return received.events
    }

    /// Whether `event` is a copy of this document by one of the operator's keys.
    private func isOperatorsCopy(_ event: Event) -> Bool {
        operators.contains(event.author) && event.kind == .applicationData && event.identifier == identifier
    }

    /// The copy kept from before, once it's checked again as a copy from the relays is; nil when there's none, or it
    /// doesn't count.
    private func keptCopy() -> Copy? {
        let data: Data?
        do {
            data = try store.load(path)
        } catch {
            log.warning("Couldn't read the kept copy of the document: \(error)")
            return nil
        }
        guard let data else { return nil }
        guard let event = try? Event(parsing: data), isOperatorsCopy(event),
              let document = try? decode(event) else {
            log.warning("Ignored the kept copy of the document: it's no longer a valid copy of an operator's")
            return nil
        }
        return Copy(event: event, document: document)
    }

    /// Keeps `copy` in place of the copy kept before.
    private func keep(_ copy: Copy) {
        do {
            try store.save(Data(copy.event.jsonText.utf8), to: path)
            log.debug("Kept a newer copy of the document")
        } catch {
            log.warning("Couldn't keep the newest copy of the document: \(error)")
        }
    }

    /// Adds the source's step to a data wipe: it removes the kept copy, so the next load has only the relays' copies.
    /// When it can't, it throws, so the wipe stays pending and runs it again. The step's ID is
    /// `nostr.operator-documents:` followed by the copy's path, so two sources in one app add two steps.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("nostr.operator-documents:\(path)") { try await self.removeKeptCopy() })
    }

    /// Removes the kept copy, if there is one.
    private func removeKeptCopy() throws {
        do {
            try store.remove(path)
        } catch {
            log.error("Couldn't remove the kept copy of the document: \(error)")
            throw error
        }
        log.info("Removed the kept copy of the document")
    }
}

/// The events one read of the relays received, which the reader keeps even when it stops waiting before the relays
/// finish.
private final class ReceivedEvents: Sendable {
    private let received = Mutex<[Event]>([])

    /// The events received so far, in the order they came.
    var events: [Event] {
        received.withLock { $0 }
    }

    /// Takes the stored events that match `filter` from the relays at `urls` of `pool`, every relay by default, until
    /// the end of their stored events; and closes the subscription then.
    func collect(_ filter: Filter, from pool: RelayPool, on urls: Set<URL>?) async {
        guard let subscription = try? await pool.subscribe(to: [filter], on: urls) else { return }
        for await update in subscription {
            switch update {
            case .event(let event, _):
                received.withLock { $0.append(event) }
            case .endOfStoredEvents:
                await pool.unsubscribe(subscription)
                return
            case .closed:
                continue
            }
        }
    }
}
