import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// Names looked up (NIP-05) from a stub domain: the key and relays a match gives, a name the domain doesn't list or
/// lists for another key, a redirect refused, a document that can't be read, and the day the answer is kept on the
/// test's clock. The names and domains are made up.
@Suite(.timeLimit(.minutes(1)))
struct NostrAddressResolverTests {
    let clock = ManualClock()
    let cache = InMemoryKeyValueStore()

    /// A resolver over `server`'s route, keeping its answers in the test's cache, on the test's clock.
    func resolver(_ server: StubServer) -> NostrAddressResolver {
        let clock = clock
        return NostrAddressResolver(route: server.makeRoute(), cache: cache, clock: clock, now: { clock.date })
    }

    /// The address `name` at `server`'s host.
    func address(_ name: String, at server: StubServer) throws -> NostrAddress {
        try #require(NostrAddress("\(name)@\(server.host)"))
    }

    /// A domain whose `nostr.json` lists `harbour` as Alice's key, with two relays, and `pier` as Bob's.
    static func domainListingNames() -> StubServer {
        StubServer { request in
            guard request.url.path == "/.well-known/nostr.json" else { return .status(404) }
            return .text(
                #"{"names":{"harbour":"\#(alice.publicKey.hexEncodedString())","#
                    + #""pier":"\#(bob.publicKey.hexEncodedString())"},"#
                    + #""relays":{"\#(alice.publicKey.hexEncodedString())":"#
                    + #"["wss://relay.example.com","wss://relay.example.org","https://not-a-relay.example.com"]}}"#,
                headers: ["Content-Type": "application/json"]
            )
        }
    }

    // MARK: Looking up

    @Test func aListedNameGivesItsKeyAndRelays() async throws {
        let server = Self.domainListingNames()
        let resolved = try #require(try await resolver(server).resolve(address("harbour", at: server)))

        #expect(resolved.key == alice.publicKey)
        #expect(resolved.relays == [relayURL, otherRelayURL])
        let request = try #require(server.requests.first)
        #expect(request.method == .get)
        #expect(request.url.absoluteString == "https://\(server.host)/.well-known/nostr.json?name=harbour")
    }

    @Test func aNameWithNoRelaysGivesItsKeyAlone() async throws {
        let server = Self.domainListingNames()
        let resolved = try #require(try await resolver(server).resolve(address("pier", at: server)))
        #expect(resolved.key == bob.publicKey)
        #expect(resolved.relays.isEmpty)
    }

    @Test func aNameTheDomainDoesntListGivesNothing() async throws {
        let server = Self.domainListingNames()
        #expect(try await resolver(server).resolve(address("lighthouse", at: server)) == nil)
    }

    @Test func aMatchIsVerifiedAndAMismatchIsnt() async throws {
        let server = Self.domainListingNames()
        let resolver = resolver(server)
        let harbour = try address("harbour", at: server)

        #expect(await resolver.verify(harbour, is: alice.publicKey))
        #expect(await resolver.verify(harbour, is: bob.publicKey) == false)
        #expect(await resolver.verify(try address("lighthouse", at: server), is: alice.publicKey) == false)
    }

    @Test func aRedirectIsRefusedAndNothingIsAskedElsewhere() async throws {
        let elsewhere = Self.domainListingNames()
        let server = StubServer { _ in
            .redirect(to: elsewhere.baseURL.appending(path: ".well-known/nostr.json"))
        }
        let resolver = resolver(server)
        let harbour = try address("harbour", at: server)

        let error = await #expect(throws: APIError.self) { try await resolver.resolve(harbour) }
        #expect(error?.statusCode == 302)
        #expect(await resolver.verify(harbour, is: alice.publicKey) == false)
        #expect(elsewhere.requests.isEmpty)
    }

    @Test(arguments: [
        "<html><body>Not found</body></html>",
        #"{"names":["harbour"]}"#,
        #"{"names":{"harbour":"npub1notahexkey"}}"#
    ])
    func aDocumentThatCantBeReadFails(_ answer: String) async throws {
        let server = StubServer { _ in .text(answer) }
        let error = await #expect(throws: APIError.self) {
            try await resolver(server).resolve(address("harbour", at: server))
        }
        #expect(error?.logDescription == "APIError.decodingFailed")
    }

    // MARK: Keeping answers

    @Test func anAnswerIsKeptForADay() async throws {
        let server = Self.domainListingNames()
        let harbour = try address("harbour", at: server)

        let first = try await resolver(server).resolve(harbour)
        clock.advance(by: .seconds(24 * 60 * 60 - 1))
        let kept = try await resolver(server).resolve(harbour)
        #expect(kept?.key == first?.key)
        #expect(kept?.relays == first?.relays)
        #expect(server.requests.count == 1)

        clock.advance(by: .seconds(1))
        _ = try await resolver(server).resolve(harbour)
        #expect(server.requests.count == 2)
    }

    @Test func aNameNotListedIsAskedAgain() async throws {
        let server = Self.domainListingNames()
        let lighthouse = try address("lighthouse", at: server)
        _ = try await resolver(server).resolve(lighthouse)
        _ = try await resolver(server).resolve(lighthouse)
        #expect(server.requests.count == 2)
    }
}
