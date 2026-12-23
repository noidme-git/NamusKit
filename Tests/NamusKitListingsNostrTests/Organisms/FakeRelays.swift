import Foundation
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import Synchronization

/// Relays in memory, as ``NostrListingService`` uses them: each keeps what it accepts, every version of it, and serves
/// what matches a read, newest first, leaving out what its author's deletions name (NIP-09). Each answers OK unless a
/// test queued another answer, and a refused event isn't kept.
actor FakeRelays: ListingRelays {
    /// The app's relay.
    static let app = URL(string: "wss://relay.example.com")!
    /// A public relay listings are copied to.
    static let mirror = URL(string: "wss://mirror.example.org")!

    private var stored: [URL: [Event]] = [:]
    private var sent: [(relay: URL, event: Event)] = []
    private var answers: [URL: [PublishOutcome]] = [:]
    /// Every read's filters, in order.
    private(set) var reads: [[Filter]] = []

    /// Queues the relay's answers to the next events it's sent.
    func answer(_ relay: URL, _ outcomes: PublishOutcome...) {
        answers[relay, default: []] += outcomes
    }

    /// Keeps `events` on the relay, as if published earlier.
    func store(_ events: Event..., on relay: URL = app) {
        stored[relay, default: []] += events
    }

    /// The events sent to the relay, in order.
    func sentEvents(to relay: URL) -> [Event] {
        sent.filter { $0.relay == relay }.map(\.event)
    }

    func publish(_ event: Event, to urls: Set<URL>) async -> [URL: PublishOutcome] {
        var outcomes: [URL: PublishOutcome] = [:]
        for url in urls.sorted(by: { $0.absoluteString < $1.absoluteString }) {
            sent.append((url, event))
            let outcome = answers[url]?.isEmpty == false
                ? answers[url, default: []].removeFirst()
                : .accepted(RelayReason(""))
            if outcome.isAccepted, stored[url, default: []].contains(where: { $0.id == event.id }) == false {
                stored[url, default: []].append(event)
            }
            outcomes[url] = outcome
        }
        return outcomes
    }

    func events(matching filters: [Filter], on urls: Set<URL>) async throws(ListingsError) -> [Event] {
        reads.append(filters)
        var found: [Event.ID: Event] = [:]
        for url in urls {
            let shown = Self.undeleted(stored[url] ?? [])
            for filter in filters {
                let matching = shown.filter(filter.matches).sorted { $0.createdAt > $1.createdAt }
                for event in matching.prefix(filter.limit ?? .max) {
                    found[event.id] = event
                }
            }
        }
        return Array(found.values)
    }

    /// The events no deletion of their author's names: by ID, or by address for a version dated no later.
    private static func undeleted(_ events: [Event]) -> [Event] {
        let deletions = events.filter { $0.kind == .deletion }
        return events.filter { event in
            !deletions.contains { deletion in
                guard deletion.author == event.author else { return false }
                if deletion.tags(named: "e").contains(where: { $0.value == event.id.hexEncodedString() }) {
                    return true
                }
                guard let address = event.address, event.createdAt <= deletion.createdAt else { return false }
                return deletion.tags(named: "a").contains { $0.value == address.tagValue }
            }
        }
    }
}

/// A moment tests move on by hand, read as the service's `now`.
final class Moment: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date = Samples.now) {
        self.date = Mutex(date)
    }

    /// The moment now.
    var now: Date {
        date.withLock { $0 }
    }

    /// Moves the moment on by `seconds`.
    func advance(by seconds: TimeInterval) {
        date.withLock { $0.addTimeInterval(seconds) }
    }
}
