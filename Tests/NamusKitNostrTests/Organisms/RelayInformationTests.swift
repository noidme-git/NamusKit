import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// A relay's information document (NIP-11) read through the fetcher, from a stub relay: every limit it publishes, the
/// conservative fallback for each one it doesn't, and what a document that can't be read gives.
///
/// The documents are made up, with neutral names; their numbers are chosen to differ from every fallback.
@Suite(.timeLimit(.minutes(1)))
struct RelayInformationTests {
    let clock = ManualClock()
    let sink = InMemoryLogSink()

    /// A fetcher over `server`'s route, on the test's clock, logging every level to the test's sink.
    func fetcher(_ server: StubServer) -> RelayInformationFetcher {
        let clock = clock
        let log = Log(category: "app", sink: sink, minimumLevel: .debug, now: { clock.date })
        return RelayInformationFetcher(route: server.makeRoute(), clock: clock, now: { clock.date }, log: log)
    }

    /// The relay's WebSocket URL on `server`'s host.
    func relay(on server: StubServer, path: String = "/") throws -> URL {
        try #require(URL(string: "wss://\(server.host)\(path)"))
    }

    /// A stub relay that answers every request with `document`, as a relay serves its information.
    static func relayServing(_ document: String, headers: [String: String] = [:]) -> StubServer {
        StubServer { _ in
            .text(document, headers: ["Content-Type": "application/nostr+json"].merging(headers) { $1 })
        }
    }

    /// A document that publishes every limit the kit reads, NIP-11's and the two extensions.
    static let fullDocument = """
        {"name":"Harbour relay","description":"A relay for tests.","supported_nips":[1,9,11,40,50],\
        "software":"https://example.com/relay-software","version":"1.2.3",\
        "limitation":{"max_message_length":131072,"max_subscriptions":40,"max_limit":1000,"max_filters":30,\
        "max_filter_values":64,"max_event_tags":100,"max_content_length":32768,"min_pow_difficulty":8,\
        "auth_required":true,"restricted_writes":true,"created_at_lower_limit":604800,"created_at_upper_limit":600,\
        "write_buckets":{"network":{"burst":60,"refill_per_second":3},"key":{"burst":20,"refill_per_second":0.2}}}}
        """

    // MARK: What a relay publishes

    @Test func aFullAnswerGivesEveryLimitTheRelayPublishes() async throws {
        let server = Self.relayServing(Self.fullDocument)
        let information = try await fetcher(server).information(for: relay(on: server))

        #expect(information.name == "Harbour relay")
        #expect(information.supportedNIPs == [1, 9, 11, 40, 50])
        #expect(information.software == "https://example.com/relay-software")
        #expect(information.version == "1.2.3")
        let limits = information.limits
        #expect(limits.maxMessageLength == 131_072)
        #expect(limits.maxSubscriptions == 40)
        #expect(limits.maxLimit == 1000)
        #expect(limits.maxFiltersPerRequest == 30)
        #expect(limits.maxValuesPerFilter == 64)
        #expect(limits.maxEventTags == 100)
        #expect(limits.maxContentLength == 32768)
        #expect(limits.minPowDifficulty == 8)
        #expect(limits.authRequired)
        #expect(limits.restrictedWrites)
        #expect(limits.oldestAccepted == .seconds(604_800))
        #expect(limits.newestAccepted == .seconds(600))
        #expect(limits.writesPerNetwork == RelayLimits.WriteBucket(burst: 60, refillPerSecond: 3))
        #expect(limits.writesPerKey == RelayLimits.WriteBucket(burst: 20, refillPerSecond: 0.2))
    }

    // MARK: What a relay leaves out

    @Test("The conservative limits: 10 filters, 50 values a filter, limit 500, 20 subscriptions, 3 days, 15 minutes")
    func theConservativeLimits() {
        let limits = RelayLimits.conservative
        #expect(limits.maxFiltersPerRequest == 10)
        #expect(limits.maxValuesPerFilter == 50)
        #expect(limits.maxLimit == 500)
        #expect(limits.maxSubscriptions == 20)
        #expect(limits.oldestAccepted == .seconds(3 * 24 * 60 * 60))
        #expect(limits.newestAccepted == .seconds(15 * 60))
        #expect(limits.maxMessageLength == nil)
        #expect(limits.maxEventTags == nil)
        #expect(limits.maxContentLength == nil)
        #expect(limits.minPowDifficulty == nil)
        #expect(limits.authRequired == false)
        #expect(limits.restrictedWrites == false)
        #expect(limits.writesPerNetwork == nil)
        #expect(limits.writesPerKey == nil)
    }

    @Test func anEmptyAnswerGivesTheConservativeLimits() async throws {
        let server = Self.relayServing("{}")
        let information = try await fetcher(server).information(for: relay(on: server))

        #expect(information.name == nil)
        #expect(information.supportedNIPs.isEmpty)
        #expect(information.software == nil)
        #expect(information.version == nil)
        #expect(information.limits == .conservative)
        #expect(sink.entries.filter { $0.level >= .warning }.isEmpty)
    }

    @Test func limitsThatCantBeLimitsFallBackOneByOne() async throws {
        let server = Self.relayServing("""
            {"name":7,"supported_nips":[11,"50",1.5,-1],"limitation":{"max_limit":"lots","max_filters":0,\
            "max_subscriptions":-5,"max_filter_values":2.5,"created_at_lower_limit":0,"created_at_upper_limit":"soon",\
            "max_message_length":1e30,"min_pow_difficulty":0,"auth_required":"yes",\
            "write_buckets":{"network":{"burst":0,"refill_per_second":3},"key":{"burst":20}}}}
            """)
        let information = try await fetcher(server).information(for: relay(on: server))

        #expect(information.name == nil)
        #expect(information.supportedNIPs == [11])
        #expect(information.limits == .conservative)
    }

    @Test(arguments: ["<html><body>Use a Nostr client</body></html>", "[1,2,3]", "", "{\"limitation\":[]"])
    func garbageGivesTheConservativeLimitsAndOneLogLine(_ answer: String) async throws {
        let server = Self.relayServing(answer)
        let information = try await fetcher(server).information(for: relay(on: server))

        #expect(information.limits == .conservative)
        #expect(information.supportedNIPs.isEmpty)
        let lines = sink.entries.filter { $0.category == "nostr.relay-information" && $0.level >= .warning }
        #expect(lines.count == 1)
    }
}
