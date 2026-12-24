import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// What the lookups log: an address resolver under "nostr.addresses", with each domain redacted and never a name
/// looked up.
extension LogCoverageTests {
    @Test func anAddressResolverLogsItsLookupsAndNeverAName() async throws {
        let clock = ManualClock()
        let key = alice.publicKey.hexEncodedString()
        let domain = StubServer { request in
            request.url.query == "name=harbour"
                ? .text(#"{"names":{"harbour":"\#(key)"},"relays":{"\#(key)":["wss://relay.example.com"]}}"#)
                : .text(#"{"names":{}}"#)
        }
        let refusing = StubServer { _ in .status(404) }
        let resolver = NostrAddressResolver(
            route: domain.makeRoute(), cache: InMemoryKeyValueStore(), clock: clock, now: { clock.date }, log: log
        )
        let harbour = try #require(NostrAddress("harbour@\(domain.host)"))

        _ = try await resolver.resolve(harbour)
        _ = try await resolver.resolve(harbour)
        _ = try await resolver.resolve(try #require(NostrAddress("lighthouse@\(domain.host)")))
        _ = await resolver.verify(harbour, is: bob.publicKey)
        _ = try? await resolver.resolve(try #require(NostrAddress("harbour@\(refusing.host)")))

        let category = "nostr.addresses"
        let host = token(domain.host)
        expectEntry(.info, category, "A name at \(host) gave a key and 1 relay(s)")
        expectEntry(.debug, category, "A name at \(host) came from the cache")
        expectEntry(.notice, category, "\(host) doesn't list the name")
        expectEntry(.notice, category, "A name at \(host) isn't the key's")
        expectEntry(
            .warning, category, "Couldn't look up a name at \(token(refusing.host)): APIError.unacceptableStatus 404"
        )
        expectNoLookupShown(under: category, hiding: [domain.host, refusing.host, "harbour", "lighthouse"])
    }

    /// Expects every entry to be under `category` or its requests' "api", and none to show `hidden`, a key, a relay's
    /// URL or the text a relay or a domain sent.
    func expectNoLookupShown(
        under category: String,
        hiding hidden: [String],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let shown = hidden + ["alice", "wss:", "https:", alice.publicKey.hexEncodedString()]
        for entry in entries {
            #expect([category, "api"].contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in shown {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
