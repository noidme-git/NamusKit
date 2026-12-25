import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// What the withdraw steps of a data wipe log, under "nostr.data-wipe": how many requests they send and how many relays
/// haven't taken them, and a relay that hasn't by its host, redacted; never a key, an event, what was posted, or a
/// relay's text.
extension LogCoverageTests {
    @Test func theWithdrawStepsLogCountsAndHostsOnly() async throws {
        let clock = ManualClock(startDate: fixedNow)
        let journal = InMemoryKeyValueStore()
        journal.save(Data("alice's earlier requests".utf8), to: "nostr.deletion.requests")
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { clock.date })
        await relays[otherRelayURL].setPolicy { _ in RelayReason("blocked: alice may not write here") }
        let bike = try #require(Event.Address(kind: .classifiedListing, author: alice.publicKey, identifier: "bike"))
        let earlierDeletion = try makeEvent(kind: .deletion, tags: [.address(bike), .kind(.classifiedListing)])
        let posted: [DeletionTarget: Set<URL>] = [
            .address(bike): [relayURL, otherRelayURL],
            .event(earlierDeletion.id, kind: .deletion): [relayURL]
        ]
        let steps = [
            DataWipe.Step.nostrDeletion(
                of: { posted }, relays: relays, signer: FakeSigner(alice), journal: journal, now: { clock.date },
                log: log
            ),
            DataWipe.Step.requestToVanish(
                from: .everywhere, relays: relays, signer: FakeSigner(alice), journal: journal, now: { clock.date },
                log: log
            )
        ]
        _ = await DataWipe(steps: steps, journal: InMemoryKeyValueStore(), clock: clock).run(withdrawing: .skipFailed)

        // Four days later, the second relay takes the requests, but nothing dated more than three days before.
        clock.advance(by: .seconds(4 * 24 * 60 * 60))
        await relays[otherRelayURL].setPolicy { event in
            event.createdAt < clock.date.addingTimeInterval(-3 * 24 * 60 * 60)
                ? RelayReason("invalid: alice's request is too old [dates.past]") : nil
        }
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore(), clock: clock).run()

        #expect(report.isComplete)
        let category = "nostr.data-wipe"
        expectEntry(.notice, category, "The journal's requests can't be read: making them again")
        expectEntry(.warning, category, "Left out 1 post(s) no deletion of the person's may name")
        expectEntry(.info, category, "Sending 1 request(s), 0 kept from an earlier try")
        expectEntry(.warning, category, "\(token("relay.example.org")) hasn't taken a request: refused (blocked)")
        expectEntry(.warning, category, "Not every relay has taken a request: refused (blocked)")
        expectEntry(.warning, category, """
            1 destination(s) refused a request and 0 may take it later: the wipe stays pending
            """)
        expectEntry(.info, category, "Sending 1 request(s), 1 kept from an earlier try")
        expectEntry(.notice, category, """
            1 destination(s) found a request too old: making it again with the date now
            """)
        expectEntry(.info, category, "Every destination took its request: 1 request(s)")
        let events = await relays[relayURL].receivedEvents + relays[otherRelayURL].receivedEvents
        expectNoLookupShown(
            under: category,
            hiding: ["relay.example.com", "relay.example.org", "bike"] + events.map { $0.id.hexEncodedString() }
        )
    }
}
