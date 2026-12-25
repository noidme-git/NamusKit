import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitSync
import NamusKitTesting
import Testing

/// What a relay transport keeps on disk: the event it made for each item, so a relaunch sends the same event, until
/// the relays have it, the entry is too old to be of use, the app removes its destination's events, as when the
/// destination's keys change, or a data wipe erases it.
@Suite(.timeLimit(.minutes(1)))
struct RelayPoolTransportJournalTests {
    let clock = ManualClock()
    let signer = FakeSigner(alice)
    let store = InMemoryFileStore()
    let relay: InMemoryRelay

    init() {
        relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
    }

    static let first = Outbox.Item(id: "note-1", destination: "everyone", payload: Data("Hello".utf8))
    static let second = Outbox.Item(id: "note-2", destination: "everyone", payload: Data("Again".utf8))

    /// A transport over `relays` keeping its events in the test's store, as a run of the app makes it.
    func transport(over relays: any RelayService, retention: Duration = .seconds(7 * 86_400)) -> RelayPoolTransport {
        transport(over: relays, store: store, retention: retention, signer: signer)
    }

    /// A transport over `relays` keeping its events in `store`, signed by `signer`.
    func transport(
        over relays: any RelayService,
        store: some FileStore,
        retention: Duration = .seconds(7 * 86_400),
        signer: FakeSigner
    ) -> RelayPoolTransport {
        RelayPoolTransport(
            relays: relays,
            store: store,
            retention: retention,
            now: { [clock] in clock.date },
            makeEvent: { [signer] item, date, _ in
                try await UnsignedEvent(
                    author: signer.publicKey,
                    kind: .textNote,
                    content: String(bytes: item.payload, encoding: .utf8) ?? "",
                    createdAt: date
                ).signed(by: signer)
            }
        )
    }

    /// The names of the files the transport keeps in its directory.
    func keptFiles() throws -> [String] {
        try store.contentsOfDirectory(at: "signed-events")
    }

    @Test func aRelaunchSendsTheIdenticalEventAgain() async throws {
        let firstRun = transport(over: LosingAnswers(relay, count: 1))
        #expect(await firstRun.send(Self.first) == .unavailable)
        clock.advance(by: .seconds(3_600))

        let secondRun = transport(over: relay)
        #expect(await secondRun.send(Self.first) == .accepted)

        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first == sent.last)
        #expect(signer.requests.count == 1)
    }

    @Test func theEntryGoesOnceTheRelaysHaveTheEvent() async throws {
        let transport = transport(over: relay)

        #expect(await transport.send(Self.first) == .accepted)
        #expect(try keptFiles().isEmpty)

        clock.advance(by: .seconds(60))
        #expect(await transport.send(Self.first) == .accepted)
        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first?.id != sent.last?.id)
    }

    @Test func anEntryPastItsRetentionGoesAtTheFirstSendOfTheNextRun() async throws {
        let firstRun = transport(over: LosingAnswers(relay, count: 1))
        #expect(await firstRun.send(Self.first) == .unavailable)
        clock.advance(by: .seconds(2 * 86_400))

        let secondRun = transport(over: relay, retention: .seconds(86_400))
        #expect(await secondRun.send(Self.second) == .accepted)
        #expect(try keptFiles().isEmpty)

        #expect(await secondRun.send(Self.first) == .accepted)
        let firstEvents = await relay.receivedEvents.filter { $0.content == "Hello" }
        #expect(firstEvents.count == 2)
        #expect(firstEvents.first?.id != firstEvents.last?.id)
    }

    @Test func aDataWipeErasesEveryKeptEvent() async throws {
        let transport = transport(over: LosingAnswers(relay, count: 2))
        #expect(await transport.send(Self.first) == .unavailable)
        #expect(await transport.send(Self.second) == .unavailable)
        var registry = Registry()

        transport.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(steps.map(\.id) == ["relay-pool-transport:signed-events"])
        #expect(steps.map(\.phase) == [.erase])
        #expect(report.isComplete)
        #expect(try keptFiles().isEmpty)
    }

    @Test func aKeptEntryThatCantBeReadIsMadeAgain() async throws {
        let firstRun = transport(over: LosingAnswers(relay, count: 1))
        #expect(await firstRun.send(Self.first) == .unavailable)
        for name in try keptFiles() {
            try store.save(Data("not an event".utf8), to: "signed-events/\(name)")
        }
        clock.advance(by: .seconds(60))

        #expect(await firstRun.send(Self.first) == .accepted)
        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first?.id != sent.last?.id)
    }

    @Test func aStoreThatCantBeReadNowLeavesTheItemForLater() async throws {
        let failing = FaultInjectingFileStore(store)
        let transport = transport(over: relay, store: failing, signer: signer)
        failing.fail([.load], with: CoreError.deviceLocked)

        #expect(await transport.send(Self.first) == .unavailable)
        #expect(await relay.receivedEvents.isEmpty)
        #expect(signer.requests.isEmpty)
    }

    // MARK: A destination's new keys

    @Test func removingADestinationsKeptEventsMakesOnlyItsItemsAgain() async throws {
        let toBob = Outbox.Item(id: "note-1", destination: "bob", payload: Data("Hello Bob".utf8))
        let toCarol = Outbox.Item(id: "note-1", destination: "carol", payload: Data("Hello Carol".utf8))
        let transport = transport(over: LosingAnswers(relay, count: 2))
        #expect(await transport.send(toBob) == .unavailable)
        #expect(await transport.send(toCarol) == .unavailable)
        clock.advance(by: .seconds(60))

        try await transport.removeKeptEvents(for: "bob")

        #expect(await transport.send(toBob) == .accepted)
        #expect(await transport.send(toCarol) == .accepted)
        let sent = await relay.receivedEvents
        try #require(sent.count == 4)
        #expect(sent[2].content == "Hello Bob")
        #expect(sent[2].createdAt == clock.date)
        #expect(sent[3] == sent[1])
        #expect(signer.requests.count == 3)
    }

    @Test func anEventMadeAsItsDestinationsEventsAreRemovedIsSentButNotKept() async throws {
        let slowSigner = FakeSigner(alice, delay: .seconds(1), clock: clock)
        let transport = transport(over: LosingAnswers(relay, count: 1), store: store, signer: slowSigner)
        let sending = Task { await transport.send(Self.first) }
        await clock.waitForSleepers(count: 1)

        try await transport.removeKeptEvents(for: Self.first.destination)
        clock.advance(by: .seconds(1))

        #expect(await sending.value == .unavailable)
        let kept = try keptFiles()
        try #require(kept.isEmpty)
        let resending = Task { await transport.send(Self.first) }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        #expect(await resending.value == .accepted)
        let sent = await relay.receivedEvents
        try #require(sent.count == 2)
        #expect(sent[1].id != sent[0].id)
        #expect(slowSigner.requests.count == 2)
    }
}
