import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// The request to vanish (NIP-62) a wipe sends: only to the relays it names, after the deletions, and the same one
/// again when a relay that couldn't take it holds the wipe back.
extension NostrWipeStepsTests {
    /// The request to vanish from `scope`, sent through `relays` and signed by alice.
    func vanish(from scope: VanishScope, relays: any RelayService) -> DataWipe.Step {
        .requestToVanish(
            from: scope, relays: relays, signer: FakeSigner(alice), journal: journal, now: { [clock] in clock.date }
        )
    }

    @Test func aRequestToVanishGoesOnlyToTheRelaysItNamesAfterTheDeletions() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        let deletion = deletion(of: [.address(bike): [relayURL, otherRelayURL]], relays: relays)

        let report = await wipe(deletion, vanish(from: .relays([relayURL]), relays: relays)).run()

        #expect(report.succeeded == ["nostr.deletion", "nostr.vanish", "messages"])
        #expect(await relays[relayURL].receivedEvents.map(\.kind) == [.deletion, .requestToVanish])
        #expect(await relays[otherRelayURL].receivedEvents.map(\.kind) == [.deletion])
        let request = try #require(await relays[relayURL].receivedEvents.last)
        #expect(request.author == alice.publicKey)
        #expect(request.tags == [Event.Tag("relay", [relayURL.absoluteString])])
    }

    @Test func aRequestToVanishEverywhereGoesToEveryRelay() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })

        let report = await wipe(vanish(from: .everywhere, relays: relays)).run()

        #expect(report.succeeded == ["nostr.vanish", "messages"])
        for url in [relayURL, otherRelayURL] {
            let request = try #require(await relays[url].receivedEvents.first)
            #expect(await relays[url].receivedEvents.count == 1)
            #expect(request.kind == .requestToVanish)
            #expect(request.tags == [Event.Tag("relay", ["ALL_RELAYS"])])
        }
    }

    @Test func aRequestToVanishARelayCantTakeHoldsTheWipeBackAndTheSameOneIsSentWhenItResumes() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        await relays[otherRelayURL].setReachable(false)
        let wipe = wipe(vanish(from: .everywhere, relays: relays))

        let first = await wipe.run()
        #expect(first.failures.first?.error as? NostrError == .requestNotTaken(refusals: 0, retries: 1))
        #expect(erased.steps.isEmpty)
        clock.advance(by: .seconds(60))
        await relays[otherRelayURL].setReachable(true)
        let resumed = await wipe.resume()

        #expect(resumed.succeeded == ["nostr.vanish", "messages"])
        let sent = await relays[relayURL].receivedEvents + relays[otherRelayURL].receivedEvents
        #expect(sent.count == 3)
        #expect(Set(sent.map(\.id)).count == 1)
    }
}
