import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitNostr
import NamusKitSync
import NamusKitTesting
import Testing

/// An outbox transport over relays, used as an outbox uses it: each item's event is made and signed only when it's
/// sent, the same event goes again until the relays have it, and what the relays answer becomes what the outbox does
/// next.
@Suite(.timeLimit(.minutes(1)))
struct RelayPoolTransportTests {
    let clock = ManualClock()
    let signer = FakeSigner(alice)
    let relay: InMemoryRelay

    init() {
        relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
    }

    /// A note to send, its words the payload.
    static let item = Outbox.Item(id: "note-1", destination: "everyone", payload: Data("Hello".utf8))

    /// A transport over `relays`, under `plan`, that makes each item a note of its payload's words, dated `datedBack`
    /// before it's made, mined to the work asked for, and signed by the test's signer.
    func transport(
        over relays: any RelayService,
        plan: PublishPlan = PublishPlan(),
        datedBack: Duration = .zero
    ) -> RelayPoolTransport {
        RelayPoolTransport(
            relays: relays,
            store: InMemoryFileStore(),
            plan: { _ in plan },
            now: { [clock] in clock.date },
            makeEvent: { [signer, clock] item, date, work in
                let note = UnsignedEvent(
                    author: signer.publicKey,
                    kind: .textNote,
                    content: String(bytes: item.payload, encoding: .utf8) ?? "",
                    createdAt: date.addingTimeInterval(-Double(datedBack.components.seconds))
                )
                var mined = note
                if let work {
                    mined = await work.mine(note, clock: clock)
                }
                return try await mined.signed(by: signer)
            }
        )
    }

    // MARK: The same event until the relays have it

    @Test func aRetryAfterALostAnswerSendsTheSameEvent() async throws {
        let relays = LosingAnswers(relay, count: 1)
        let transport = transport(over: relays)

        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(90))
        #expect(await transport.send(Self.item) == .accepted)

        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first?.id == sent.last?.id)
        #expect(await relay.storedEvents.map(\.id) == [try #require(sent.first).id])
        #expect(signer.requests.count == 1)
    }

    @Test func anEventIsMadeWhenItsItemIsSentNotBefore() async throws {
        let transport = transport(over: relay)
        clock.advance(by: .seconds(2 * 86_400))

        #expect(await transport.send(Self.item) == .accepted)

        #expect(await relay.storedEvents.map(\.createdAt) == [clock.date])
    }

    // MARK: In an outbox

    @Test func anItemALinkTookWithNoReceiptFallsBackToTheRelays() async throws {
        let link = DroppingLink()
        let outbox = Outbox(
            transports: [link, transport(over: relay)],
            store: InMemoryFileStore(),
            policy: Outbox.Policy(fallbackDelay: .seconds(30)),
            clock: clock,
            now: { [clock] in clock.date }
        )
        let updates = await outbox.updates()
        try await outbox.start()
        await outbox.add(Self.item)
        for await update in updates where update.state == .accepted {
            break
        }
        #expect(link.sentCount == 1)

        clock.advance(by: .seconds(30))

        #expect(await eventually { await relay.storedEvents.count == 1 })
        await outbox.stop()
    }
}
