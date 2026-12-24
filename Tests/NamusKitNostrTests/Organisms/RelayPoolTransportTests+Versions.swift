import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitSync
import NamusKitTesting
import Testing

/// Items that say an event: one for a version of something its author replaces, such as a listing, takes the place
/// of the version queued before it, so an edit made offline goes instead of what it edits.
extension RelayPoolTransportTests {
    /// The listing of a bike at `price`: an addressable event, whose author edits it by sending a newer version.
    func bike(at price: String) -> UnsignedEvent {
        UnsignedEvent(
            author: signer.publicKey,
            kind: .classifiedListing,
            tags: [.identifier("bike")],
            content: price,
            createdAt: clock.date
        )
    }

    /// A transport over `relays` that sends the event each item says, dated when it's sent and signed by the test's
    /// signer.
    func eventTransport(over relays: any RelayService) -> RelayPoolTransport {
        RelayPoolTransport(
            relays: relays,
            store: InMemoryFileStore(),
            now: { [clock] in clock.date },
            makeEvent: { [signer] item, date, _ in
                var event = try UnsignedEvent(parsing: item.payload)
                event.createdAt = date
                return try await event.signed(by: signer)
            }
        )
    }

    /// An outbox over `store` sending through `transport`, on the test's clock.
    func outbox(over store: InMemoryFileStore, through transport: RelayPoolTransport) -> Outbox {
        Outbox(transports: [transport], store: store, clock: clock, now: { [clock] in clock.date })
    }

    /// Alice's events of three kinds, and the replacement key of an item that says each: an addressable event's
    /// address, a replaceable one's with an empty `d`, and none for a regular event, whatever its tags.
    static let eventsAndKeys: [(UnsignedEvent, String?)] = {
        let author = alice.publicKey
        let hex = author.hexEncodedString()
        return [
            (UnsignedEvent(author: author, kind: .classifiedListing, tags: [.identifier("bike")], createdAt: fixedNow),
             "30402:\(hex):bike"),
            (UnsignedEvent(author: author, kind: .metadata, createdAt: fixedNow), "0:\(hex):"),
            (UnsignedEvent(author: author, kind: .textNote, tags: [.identifier("bike")], createdAt: fixedNow), nil)
        ]
    }()

    @Test(arguments: eventsAndKeys)
    func anItemSayingAnEventWithAnAddressIsAVersionOfIt(event: UnsignedEvent, key: String?) throws {
        let item = Outbox.Item(id: "post-1", destination: "everyone", event: event, priority: .high)

        #expect(item.replacementKey == key)
        #expect(try UnsignedEvent(parsing: item.payload) == event)
        #expect(item.id == "post-1")
        #expect(item.destination == "everyone")
        #expect(item.priority == .high)
    }

    @Test func anEditQueuedOfflineTakesThePlaceOfTheVersionItEdits() async throws {
        let store = InMemoryFileStore()
        let offline = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        await offline.setReachable(false)
        let firstRun = outbox(over: store, through: eventTransport(over: offline))
        try await firstRun.start()
        await firstRun.add(Outbox.Item(id: "bike-1", destination: "everyone", event: bike(at: "100")))
        await firstRun.stop()

        let nextRun = outbox(over: store, through: eventTransport(over: relay))
        await nextRun.add(Outbox.Item(id: "bike-2", destination: "everyone", event: bike(at: "90")))
        try await nextRun.start()

        #expect(await eventually { await nextRun.state(of: "bike-2", to: "everyone") == .accepted })
        #expect(await relay.receivedEvents.map(\.content) == ["90"])
        #expect(await nextRun.state(of: "bike-1", to: "everyone") == nil)
        #expect(signer.requests.count == 1)
    }
}
