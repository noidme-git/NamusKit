import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting
import Testing

/// What the Nostr adapter logs: at the level docs/KITS.md sets, under "listings-nostr", with changes and listings
/// redacted, a relay by its host alone, and never a listing's words, its place, a key or a relay's text.
///
/// The tests drive the service over relays in memory, so they sit with the organisms. Listings and the relays'
/// reasons speak of a road bicycle in the Old Town; no message may show them.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let relays = FakeRelays()
    let store = InMemoryFileStore()
    let moment = Moment()
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let categories: CategoryTree

    init() throws {
        categories = try Samples.categories()
    }

    /// The log every service is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func service(mirrors: Set<URL> = [FakeRelays.mirror]) -> NostrListingService {
        let moment = moment
        return .testing(
            relays: relays, store: store, categories: categories, mirrors: mirrors, now: { moment.now }, log: log
        )
    }

    func token(_ text: String) -> String {
        redactor.redact(text)
    }

    @Test func aCreateARefusedChangeAndADeletionLogTheirOutcomesAtTheirLevels() async throws {
        let service = service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-1")).id
        await relays.answer(FakeRelays.app, .refused(RelayReason("blocked: Road bicycle")))
        _ = try? await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        try await service.delete(id, key: .sample("delete-1"))

        #expect(sink.entries.map(Written.init) == [
            Written(.info, "The relay took the change \(token("write-1"))"),
            Written(.info, "1 of 1 mirror(s) took the change \(token("write-1"))"),
            Written(
                .warning,
                "The relay didn't take the change \(token("move-1")): refused (blocked), ListingsError.notAllowed"
            ),
            Written(.info, "Every relay took the deletion of \(token(id.rawValue))")
        ])
    }

    @Test func aChangeThePoolDidntSendToTheAppsRelayIsLoggedAsNotSent() async throws {
        await relays.makeUnreachable(FakeRelays.app)

        _ = try? await service().create(in: Samples.bicycles, Samples.content(), key: .sample("write-1"))

        #expect(sink.entries.map(Written.init) == [
            Written(
                .warning,
                "The relay didn't take the change \(token("write-1")): not sent to it, ListingsError.notAllowed"
            )
        ])
    }

    @Test func theLogShowsNoListingsWordsPlaceOrKeys() async throws {
        let service = service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-1")).id
        await relays.answer(FakeRelays.app, .refused(RelayReason("blocked: Road bicycle")))
        _ = try? await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        let nearby = ListingQuery(text: "road", area: .around(Samples.square, radius: .kilometers(1)))
        _ = try await service.search(nearby, page: nil)
        _ = try? await service.search(ListingQuery(area: .region("north")), page: nil)

        let entries = sink.entries
        #expect(entries.count >= 4)
        let hidden = [
            "Road", "road", "Serviced", "Old Town", "u281", "48.137", "north", "write-1", "move-1",
            Samples.seller.publicKey.hexEncodedString(), "relay.example", "mirror.example"
        ]
        for entry in entries {
            #expect(entry.category == "listings-nostr")
            for text in hidden {
                #expect(!entry.message.contains(text), "\(entry.message)")
            }
        }
    }

    @Test func aRelayOtherThanTheAppsIsLoggedByItsHostAlone() async throws {
        let id = try await service(mirrors: [FakeRelays.mirror, FakeRelays.secondMirror])
            .create(in: Samples.bicycles, Samples.content(), key: .sample("write-1")).id
        await relays.answer(FakeRelays.secondMirror, .refused(RelayReason("blocked: the seller's road bicycle")))

        _ = try? await service(mirrors: []).delete(id, key: .sample("delete-1"))

        let entries = sink.entries
        #expect(entries.contains { $0.level == .warning && $0.message.contains("second.example.net") })
        for message in entries.map(\.message) {
            #expect(!message.contains("wss://"), "\(message)")
            #expect(!message.contains("/listings"), "\(message)")
            #expect(!message.contains("bicycle"), "\(message)")
            #expect(!message.contains(id.rawValue), "\(message)")
        }
    }

    @Test func aSignerThatSignsAnotherEventSendsNoChangeAndNoDeletion() async throws {
        let id = try await service().create(in: Samples.bicycles, Samples.content(), key: .sample("write-1")).id
        let sent = await relays.sentEvents(to: FakeRelays.app)
        let moment = moment
        let service = NostrListingService.testing(
            relays: relays, store: store, categories: categories,
            signer: FakeSigner(Samples.seller, fallback: .wrongSignature), now: { moment.now }, log: log
        )

        await #expect(throws: ListingsError.unexpected) {
            try await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        }
        await #expect(throws: ListingsError.unexpected) {
            try await service.delete(id, key: .sample("delete-1"))
        }

        #expect(await relays.sentEvents(to: FakeRelays.app) == sent)
        #expect(sink.entries.suffix(2).map(Written.init) == [
            Written(.error, "The signer signed another event than the change \(token("move-1"))"),
            Written(.error, "The signer signed another event than the deletion of \(token(id.rawValue))")
        ])
    }

    @Test func savedListingsSealedInAFormTheKitCantOpenAreLoggedAsLeftAsTheyAre() async throws {
        let theirs = try UnsignedEvent(
            author: Samples.seller.publicKey, kind: .bookmarks,
            content: NostrListingServiceTests.sealedWithNIP04, createdAt: Samples.now
        ).signed(with: Samples.seller)
        await relays.store(theirs)

        _ = try? await service().savedListings()

        #expect(sink.entries.map(Written.init) == [
            Written(.error, "The saved listings are sealed in a form this kit can't open, so they're left as they are")
        ])
    }

    /// An entry as the tests compare it: its level and message, under the kit's category.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ message: String, category: String = "listings-nostr") {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.message, category: entry.category)
        }

        var description: String {
            "\(level) \(category): \(message)"
        }
    }
}
