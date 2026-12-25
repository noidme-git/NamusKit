import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting

/// A marketplace in memory, as the service's suites share it: the app's relay and a public mirror, a clock, and the
/// file store the services keep their records in. A relaunch is a new service over the same store and relays.
struct Marketplace {
    /// The app's relay.
    static let appURL = URL(string: "wss://relay.example.com")!
    /// A public relay listings are copied to.
    static let mirrorURL = URL(string: "wss://mirror.example.org")!
    /// The marketplace's currency, the samples' euros, with the standard price bands.
    static let indexing = ListingIndexing(currencyCode: "EUR")

    let clock: ManualClock
    let store: InMemoryFileStore
    let app: InMemoryRelay
    let mirror: InMemoryRelay
    let relays: RelayGroup
    let categories: CategoryTree

    init() throws {
        let clock = ManualClock(startDate: Samples.now)
        self.clock = clock
        store = InMemoryFileStore()
        app = InMemoryRelay(url: Self.appURL, now: { clock.date })
        mirror = InMemoryRelay(url: Self.mirrorURL, now: { clock.date })
        relays = RelayGroup([app, mirror])
        categories = try Samples.categories()
    }

    var codec: ListingEventCodec {
        ListingEventCodec(categories: categories)
    }

    /// The service as the seller, unless `signer` is another's, over both relays, in euros, publishing to the app's
    /// relay and copying to `mirrors`, with `moderation` deciding which listings show and the operator's word on each,
    /// none by default, and people named by `people`.
    func service(
        mirrors: Set<URL> = [Self.mirrorURL],
        photos: BlossomClient? = nil,
        signer: any NostrSigner = LocalSigner(Samples.seller),
        people: PersonKeys = .npub,
        moderation: NostrListingService.Moderation? = nil,
        log: Log = .disabled
    ) -> NostrListingService {
        let clock = clock
        return NostrListingService(
            relays: relays,
            signer: signer,
            people: people,
            codec: codec,
            configuration: .init(relay: Self.appURL, indexing: Self.indexing, mirrorRelays: mirrors),
            store: store,
            photos: photos,
            moderation: moderation,
            now: { clock.date },
            log: log
        )
    }

    /// Keeps `event` on `relay`, as if it was published there earlier.
    func keep(_ event: Event, on relay: InMemoryRelay) async throws {
        let result = await relay.publish(event, plan: PublishPlan())
        guard result.verdict == .accepted else {
            throw KeepingRefused(verdict: result.verdict)
        }
    }

    /// The events of `kinds` the relay was sent, in order.
    func received(on relay: InMemoryRelay, kinds: Set<Event.Kind>) async -> [Event] {
        await relay.receivedEvents.filter { kinds.contains($0.kind) }
    }

    /// Moves the clock on by `seconds`.
    func advance(by seconds: Int) {
        clock.advance(by: .seconds(seconds))
    }
}

/// A relay refused an event a test meant it to keep.
struct KeepingRefused: Error {
    let verdict: PublishVerdict
}

extension Event.Kind {
    /// NIP-99's classified listing, the codec's kind by default.
    static let listing = Event.Kind.classifiedListing
}
