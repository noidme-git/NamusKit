import Foundation
import NamusKitAPI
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

    // MARK: Asking

    @Test func itAsksTheRelaysOwnURLInItsHTTPFormForNostrJSON() async throws {
        let server = Self.relayServing("{}")
        let fetcher = fetcher(server)
        _ = try await fetcher.information(for: relay(on: server, path: "/inbox"))
        _ = try await fetcher.information(for: try #require(URL(string: "ws://\(server.host)/")))

        let requests = server.requests
        #expect(requests.map(\.method) == [.get, .get])
        #expect(requests.map(\.url.absoluteString) == ["https://\(server.host)/inbox", "http://\(server.host)/"])
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Accept") == "application/nostr+json" })
    }

    @Test(arguments: ["https://HOST/", "http://HOST/", "mailto:relay@HOST", "wss:///"])
    func aURLThatIsntARelaysIsNeverAsked(_ text: String) async throws {
        let server = Self.relayServing("{}")
        let address = try #require(URL(string: text.replacingOccurrences(of: "HOST", with: server.host)))
        let error = await #expect(throws: APIError.self) { try await fetcher(server).information(for: address) }
        #expect(error?.logDescription == "APIError.invalidURL")
        #expect(server.requests.isEmpty)
    }

    @Test func aRelayThatAnswersWithAnErrorFailsAsTheRequestDid() async throws {
        let server = StubServer { _ in .status(404) }
        let error = await #expect(throws: APIError.self) {
            try await fetcher(server).information(for: relay(on: server))
        }
        #expect(error?.statusCode == 404)
    }

    // MARK: Keeping answers

    @Test func eachRelaysAnswerIsKeptForADay() async throws {
        let server = Self.relayServing(Self.fullDocument)
        let fetcher = fetcher(server)

        let read = try await fetcher.information(for: relay(on: server))
        clock.advance(by: .seconds(24 * 60 * 60 - 1))
        #expect(try await fetcher.information(for: relay(on: server)) == read)
        #expect(server.requests.count == 1)

        clock.advance(by: .seconds(1))
        #expect(try await fetcher.information(for: relay(on: server)) == read)
        #expect(server.requests.count == 2)
    }

    @Test func anAnswerKeptForOneRelayIsntAnothersOnTheSameFetcher() async throws {
        let full = Self.relayServing(Self.fullDocument)
        let empty = Self.relayServing("{}")
        // One stub route reaches every live stub server, each by its host.
        let fetcher = fetcher(full)

        let fullInformation = try await fetcher.information(for: relay(on: full))
        let emptyInformation = try await fetcher.information(for: relay(on: empty))
        #expect(fullInformation.limits.maxLimit == 1000)
        #expect(emptyInformation.limits == .conservative)
        #expect(full.requests.count == 1)
        #expect(empty.requests.count == 1)
    }

    @Test func aFailureIsntKept() async throws {
        let server = StubServer(responses: [.status(404), .text("{}")])
        let fetcher = fetcher(server)
        _ = try? await fetcher.information(for: relay(on: server))
        #expect(try await fetcher.information(for: relay(on: server)).limits == .conservative)
        #expect(server.requests.count == 2)
    }

    // MARK: The relay's clock

    @Test func theDateHeaderGivesTheRelaysClockOffset() async throws {
        let relayTime = clock.date.addingTimeInterval(125)
        let ahead = Self.relayServing("{}", headers: ["Date": relayTime.formatted(Date.HTTPFormatStyle())])
        let behind = Self.relayServing(
            "{}", headers: ["Date": clock.date.addingTimeInterval(-30).formatted(Date.HTTPFormatStyle())]
        )
        let silent = Self.relayServing("{}")

        let aheadInformation = try await fetcher(ahead).information(for: relay(on: ahead))
        #expect(aheadInformation.serverDate == relayTime)
        #expect(aheadInformation.clockOffset == .seconds(125))
        #expect(try await fetcher(behind).information(for: relay(on: behind)).clockOffset == .seconds(-30))
        let silentInformation = try await fetcher(silent).information(for: relay(on: silent))
        #expect(silentInformation.serverDate == nil)
        #expect(silentInformation.clockOffset == nil)
    }

    @Test func aKeptAnswersClockOffsetFollowsTheDevicesClockOnceSomeoneSetsIt() async throws {
        // The device's clock is 20 minutes slow as the relay answers.
        let relayTime = clock.date.addingTimeInterval(20 * 60)
        let server = Self.relayServing("{}", headers: ["Date": relayTime.formatted(Date.HTTPFormatStyle())])
        let fetcher = fetcher(server)
        #expect(try await fetcher.information(for: relay(on: server)).clockOffset == .seconds(20 * 60))

        // An hour on, someone sets the device's clock right: the kept answer's offset follows it.
        clock.advance(by: .seconds(60 * 60))
        clock.adjustDate(by: .seconds(20 * 60))
        let kept = try await fetcher.information(for: relay(on: server))
        #expect(kept.clockOffset == .zero)
        #expect(kept.serverDate == relayTime)
        #expect(server.requests.count == 1)
    }

    // MARK: What a relay leaves out

    @Test("The conservative limits: 10 filters, 50 values a filter, limit 500, 20 subscriptions, and no dates")
    func theConservativeLimits() {
        let limits = RelayLimits.conservative
        #expect(limits.maxFiltersPerRequest == 10)
        #expect(limits.maxValuesPerFilter == 50)
        #expect(limits.maxLimit == 500)
        #expect(limits.maxSubscriptions == 20)
        #expect(limits.oldestAccepted == nil)
        #expect(limits.newestAccepted == nil)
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

    /// Some relay software publishes only four fields, and no dates: what it accepts is left unknown, not guessed.
    @Test func aRelayThatPublishesNoDatesLeavesTheDatesItAcceptsUnknown() async throws {
        let server = Self.relayServing("""
            {"supported_nips":[1,11],"limitation":{"max_message_length":131072,"max_subscriptions":20,"max_limit":500}}
            """)
        let limits = try await fetcher(server).information(for: relay(on: server)).limits

        #expect(limits.maxMessageLength == 131_072)
        #expect(limits.oldestAccepted == nil)
        #expect(limits.newestAccepted == nil)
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
