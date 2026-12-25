import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitSync
import NamusKitTesting
import Testing

/// What a relay transport logs under "nostr.transport": each event it makes, keeps, sends again and makes again, and
/// what fails in its store, with item and event IDs redacted, never an item's destination or an event's content.
extension LogCoverageTests {
    /// An item whose ID, destination and words name alice, which no entry may show.
    static let alicesNote = Outbox.Item(id: "alice's note", destination: "alice", payload: Data("alice's words".utf8))

    /// A transport over `relays` logging to the test's log, keeping its events in `store`, making each item a note of
    /// its payload's words signed by `signer`, dated by `clock`.
    func relayTransport(
        over relays: any RelayService,
        store: some FileStore = InMemoryFileStore(),
        retention: Duration = .seconds(7 * 86_400),
        signer: FakeSigner = FakeSigner(alice),
        clock: ManualClock
    ) -> RelayPoolTransport {
        RelayPoolTransport(
            relays: relays,
            store: store,
            retention: retention,
            now: { [clock] in clock.date },
            log: log,
            makeEvent: { item, date, _ in
                try await UnsignedEvent(
                    author: signer.publicKey,
                    kind: .textNote,
                    content: String(bytes: item.payload, encoding: .utf8) ?? "",
                    createdAt: date
                ).signed(by: signer)
            }
        )
    }

    var note: String { token(Self.alicesNote.id) }

    @Test func aRelayTransportLogsWhatItMakesKeepsAndMakesAgain() async throws {
        let clock = ManualClock()
        let losing = ScriptedRelays([.retry(after: nil), .remake(.tooOld), .accepted])
        let transport = relayTransport(over: losing, clock: clock)
        _ = await transport.send(Self.alicesNote)
        clock.advance(by: .seconds(3 * 86_400))
        _ = await transport.send(Self.alicesNote)
        let tooOldNow = relayTransport(over: ScriptedRelays([.remake(.tooOld)]), clock: clock)
        _ = await tooOldNow.send(Self.alicesNote)

        let sent = losing.events
        expectEntry(.debug, "nostr.transport", "Made event \(token(sent[0])) for item \(note)")
        expectEntry(.debug, "nostr.transport", "Sending event \(token(sent[0])) kept for item \(note) again")
        expectEntry(.warning, "nostr.transport", "Making the event for item \(note) again: remake (too old)")
        expectEntry(.debug, "nostr.transport", "Made event \(token(sent[2])) for item \(note)")
        expectEntry(
            .error,
            "nostr.transport",
            "Gave up on item \(note) this try: the event made for it now is still remake (too old)"
        )
        expectNothingPersonal(revealing: sent)
    }

    @Test func aRelayTransportLogsWhatItCantMakeOrReadBack() async throws {
        let clock = ManualClock()
        let store = InMemoryFileStore()
        let refusing = relayTransport(
            over: ScriptedRelays([]),
            signer: FakeSigner(alice, answers: [.refusal]),
            clock: clock
        )
        _ = await refusing.send(Self.alicesNote)
        let relays = ScriptedRelays([.retry(after: nil), .accepted])
        let transport = relayTransport(over: relays, store: store, clock: clock)
        _ = await transport.send(Self.alicesNote)
        for name in try store.contentsOfDirectory(at: "signed-events") {
            try store.save(Data([1, 2, 3]), to: "signed-events/\(name)")
        }
        _ = await transport.send(Self.alicesNote)

        expectEntry(.warning, "nostr.transport", "Couldn't make the event for item \(note): SignerError.refused")
        expectEntry(
            .warning,
            "nostr.transport",
            "The event kept for item \(note) can't be read back, so it's made again: WireError.truncated"
        )
        expectNothingPersonal()
    }

    @Test func aRelayTransportLogsWhatFailsInItsStore() async throws {
        let clock = ManualClock()
        let store = FaultInjectingFileStore()
        let transport = relayTransport(over: ScriptedRelays([.accepted, .accepted]), store: store, clock: clock)
        store.fail([.contentsOfDirectory], with: CoreError.deviceLocked)
        store.fail([.save, .remove], with: CoreError.outOfSpace)
        _ = await transport.send(Self.alicesNote)
        store.stopFailing()
        store.fail([.load], with: CoreError.deviceLocked)
        _ = await transport.send(Self.alicesNote)

        expectEntry(.warning, "nostr.transport", "Couldn't remove the kept events older than")
        expectEntry(.warning, "nostr.transport", "Couldn't keep event")
        expectEntry(.warning, "nostr.transport", "for item \(note): CoreError.outOfSpace")
        expectEntry(
            .warning,
            "nostr.transport",
            "Couldn't remove the event kept for item \(note): CoreError.outOfSpace"
        )
        expectEntry(
            .warning,
            "nostr.transport",
            "Couldn't read the event kept for item \(note): CoreError.deviceLocked"
        )
        expectNothingPersonal()
    }

    @Test func aRelayTransportLogsTheEventsItRemovesForADestination() async throws {
        let clock = ManualClock()
        let store = FaultInjectingFileStore()
        let transport = relayTransport(over: ScriptedRelays([]), store: store, clock: clock)
        _ = await transport.send(Self.alicesNote)
        try await transport.removeKeptEvents(for: Self.alicesNote.destination)
        store.fail([.contentsOfDirectory], with: CoreError.permissionDenied)
        await #expect(throws: CoreError.permissionDenied) {
            try await transport.removeKeptEvents(for: Self.alicesNote.destination)
        }
        let relays = ScriptedRelays([])
        let slow = relayTransport(
            over: relays,
            signer: FakeSigner(alice, delay: .seconds(1), clock: clock),
            clock: clock
        )
        let sending = Task { await slow.send(Self.alicesNote) }
        await clock.waitForSleepers(count: 1)
        try await slow.removeKeptEvents(for: Self.alicesNote.destination)
        clock.advance(by: .seconds(1))
        _ = await sending.value

        let destination = token(Self.alicesNote.destination)
        expectEntry(.info, "nostr.transport", "Removed 1 kept event(s) for \(destination)")
        expectEntry(
            .error,
            "nostr.transport",
            "Couldn't remove the events kept for \(destination): CoreError.permissionDenied"
        )
        let made = try #require(relays.events.first)
        expectEntry(
            .debug,
            "nostr.transport",
            "Not keeping event \(token(made)) for item \(note): its destination's events were removed as it was made"
        )
        expectNothingPersonal(revealing: [made])
    }

    @Test func aRelayTransportLogsWhatItDropsAndErases() async throws {
        let clock = ManualClock()
        let store = FaultInjectingFileStore()
        let firstRun = relayTransport(over: ScriptedRelays([]), store: store, clock: clock)
        _ = await firstRun.send(Self.alicesNote)
        clock.advance(by: .seconds(2 * 86_400))
        let nextRun = relayTransport(over: ScriptedRelays([]), store: store, retention: .seconds(86_400), clock: clock)
        _ = await nextRun.send(Self.alicesNote)
        var registry = Registry()
        nextRun.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        store.fail([.remove], with: CoreError.permissionDenied)
        _ = await wipe.run()
        store.stopFailing()
        _ = await wipe.run()

        expectEntry(.debug, "nostr.transport", "Removed 1 kept event(s) older than")
        expectEntry(.error, "nostr.transport", "Couldn't remove the kept events: CoreError.permissionDenied")
        expectEntry(.notice, "nostr.transport", "Removed every kept event")
        expectNothingPersonal()
    }
}
