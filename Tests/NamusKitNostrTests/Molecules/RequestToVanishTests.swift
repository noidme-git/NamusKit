import Foundation
import NamusKitNostr
import Testing

/// Requests to vanish (NIP-62): the relays they name, in the tags NIP-62 spells, and the request that can't be made.
struct RequestToVanishTests {
    @Test func aRequestToVanishFromSomeRelaysNamesEachOnceInOrder() throws {
        let request = try UnsignedEvent.requestToVanish(
            from: .relays([otherRelayURL, relayURL, otherRelayURL]),
            by: alice.publicKey,
            reason: "leaving",
            createdAt: fixedNow
        )

        #expect(request.kind == .requestToVanish)
        #expect(request.kind.rawValue == 62)
        #expect(request.author == alice.publicKey)
        #expect(request.content == "leaving")
        #expect(request.createdAt == fixedNow)
        #expect(request.tags.map(\.fields) == [
            ["relay", "wss://relay.example.org"],
            ["relay", "wss://relay.example.com"]
        ])
    }

    @Test func aRequestToVanishFromEverywhereNamesAllRelays() throws {
        let request = try UnsignedEvent.requestToVanish(from: .everywhere, by: alice.publicKey, createdAt: fixedNow)

        #expect(request.kind == .requestToVanish)
        #expect(request.content.isEmpty)
        #expect(request.tags.map(\.fields) == [["relay", "ALL_RELAYS"]])
    }

    @Test func aRequestToVanishThatNamesNoRelayIsRefused() {
        #expect(throws: NostrError.invalidRequestToVanish) {
            try UnsignedEvent.requestToVanish(from: .relays([]), by: alice.publicKey, createdAt: fixedNow)
        }
    }

    /// A scoped request names only relays: a URL that isn't one, `ALL_RELAYS` above all, which would widen it to
    /// every relay, is refused rather than written into a `relay` tag.
    @Test(arguments: ["ALL_RELAYS", "https://relay.example.com", "wss://", "relay.example.com"])
    func aRequestToVanishThatNamesSomethingOtherThanARelayIsRefused(_ text: String) throws {
        let notARelay = try #require(URL(string: text))
        #expect(throws: NostrError.invalidRequestToVanish) {
            try UnsignedEvent.requestToVanish(
                from: .relays([relayURL, notARelay]), by: alice.publicKey, createdAt: fixedNow
            )
        }
    }

    @Test func aSignedRequestToVanishIsAnEventLikeAnyOther() throws {
        let request = try UnsignedEvent.requestToVanish(
            from: .relays([relayURL]), by: alice.publicKey, createdAt: fixedNow
        ).signed(with: alice)

        #expect(try Event(parsing: Data(JSONEncoder().encode(request))) == request)
    }
}
