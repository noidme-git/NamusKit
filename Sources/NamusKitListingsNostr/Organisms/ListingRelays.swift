import Foundation
import NamusKitListings
import NamusKitNostr

/// The relays as ``NostrListingService`` uses them: publishing an event to some of them, and reading the stored events
/// that match filters. Its adapters are a `RelayPool`, in the app, and an in-memory fake, in the tests.
protocol ListingRelays: Sendable {
    /// Publishes `event` to the relays at `urls`, and returns each one's answer, by URL, and the relays it was
    /// deferred at for their health, which may take it when it's sent again. A URL in neither is left out: one it
    /// can't reach, and one whose relay would refuse the event, as the relay's published limits say.
    func publish(_ event: Event, to urls: Set<URL>) async -> Publication

    /// The stored events on the relays at `urls` that match any of `filters`, each once.
    ///
    /// - Throws: ``ListingsError`` when every relay asked closed the read without an event: for want of credentials,
    ///   a rate limit or its policy.
    func events(matching filters: [Filter], on urls: Set<URL>) async throws(ListingsError) -> [Event]
}

/// A `RelayPool` as ``ListingRelays``: a read is a subscription that ends with the end of stored events, or once it
/// holds as many events as its filters ask for at most, so a relay that sends more can't make it hold more.
///
/// An event goes to the relays at the URLs as the pool publishes under a plan, which sends none of them an event it
/// would refuse, as its published limits say, defers it at those its health rests or has paused writes to, and
/// reaches a URL it has no relay for as it makes one; with none made, the URL is left out.
struct PoolRelays: ListingRelays {
    /// The most events a read without a limit holds.
    static let maximumUnlimitedEvents = 500

    let pool: RelayPool

    func publish(_ event: Event, to urls: Set<URL>) async -> Publication {
        let result = await pool.publish(event, plan: PublishPlan(relays: urls))
        return Publication(outcomes: result.outcomes, deferred: Set(result.deferred.keys))
    }

    func events(matching filters: [Filter], on urls: Set<URL>) async throws(ListingsError) -> [Event] {
        let subscription: Subscription
        do {
            subscription = try await pool.subscribe(to: filters, on: urls)
        } catch {
            throw .unexpected
        }
        let most = filters.reduce(0) { $0 + ($1.limit ?? Self.maximumUnlimitedEvents) } * max(1, urls.count)
        var events: [Event] = []
        var closings: [URL: RelayReason] = [:]
        for await update in subscription {
            switch update {
            case .event(let event, _):
                events.append(event)
                if events.count >= most {
                    await pool.unsubscribe(subscription)
                    return events
                }
            case .closed(let reason, let relay):
                closings[relay] = reason
            case .endOfStoredEvents:
                await pool.unsubscribe(subscription)
                if events.isEmpty, !urls.isEmpty, urls.allSatisfy({ closings[$0] != nil }),
                   let reason = closings.values.first {
                    throw Self.error(closing: reason)
                }
                return events
            }
        }
        return events
    }

    /// What a relay's closing of a read means to the kit.
    static func error(closing reason: RelayReason) -> ListingsError {
        switch reason.code {
        case .credentialRequired: .unauthorized
        case .rateLimited: .rateLimited(retryAfter: nil)
        case .restricted, .blocked: .notAllowed
        default: .serverUnavailable
        }
    }
}
