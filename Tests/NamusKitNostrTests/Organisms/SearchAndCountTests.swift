import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import NamusKitWire
import Testing

/// Relays on scripted servers in one pool, each publishing one of the given documents as its information (NIP-11)
/// from a stub server of its own, which stays up as long as the pool does; the pool's date at ``fixedNow``.
struct InformedPool {
    let informed: [InformedRelay]
    let relays: [RelayHarness]
    let pool: RelayPool

    /// A pool of a relay for each of `documents`, each publishing it, read through one fetcher, logging to `log`.
    init(_ documents: [String], log: Log = .disabled) throws {
        informed = try documents.map { try InformedRelay($0) }
        relays = informed.map { RelayHarness(url: $0.url, log: log) }
        pool = RelayPool(
            relays: relays.map(\.relay),
            information: informed[0].fetcher,
            clock: ManualClock(),
            now: { fixedNow },
            log: log
        )
    }

    /// The relays' URLs, in the order of their documents.
    var urls: [URL] {
        informed.map(\.url)
    }

    /// Starts the pool, and returns each relay's socket once each is open.
    func open() async throws -> [ScriptedSocket] {
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for harness in relays {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }
        return sockets
    }
}

/// Searching (NIP-50) through a pool: a search goes only to the relays that list NIP-50, as a relay that doesn't
/// search sends every event the rest of the filter matches.
@Suite(.timeLimit(.minutes(1)))
struct SearchAndCountTests {
    /// What a relay that searches publishes about itself.
    static let searching = #"{"supported_nips":[1,11,45,50]}"#
    /// What a relay that doesn't search publishes.
    static let plain = #"{"supported_nips":[1,11]}"#

    /// Checks that `socket` was sent nothing before a subscription made now, so nothing before it went out.
    static func expectNothingSent(on socket: ScriptedSocket, in pool: RelayPool) async throws {
        let probe = try await pool.subscribe(to: [Filter(kinds: [.metadata])], id: "probe")
        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "probe", filters: [Filter(kinds: [.metadata])]))
        withExtendedLifetime(probe) {}
    }

    @Test func aFilterKeepsItsSearchInItsJSON() throws {
        let filter = Filter(kinds: [.textNote], search: "red bicycle")

        #expect(JSONValue.canonicalText(filter.json) == #"{"kinds":[1],"search":"red bicycle"}"#)
        #expect(try Filter(json: filter.json) == filter)
        #expect(throws: NostrError.malformedFilter) {
            try Filter(json: JSONValue(parsing: Data(#"{"search":5}"#.utf8)))
        }
    }

    @Test func whichEventsASearchFindsIsTheRelays() throws {
        let filter = Filter(kinds: [.textNote], search: "bicycle")

        #expect(filter.matches(try makeEvent("a lamp for sale")))
        #expect(filter.matches(try makeEvent("+", kind: .reaction)) == false)
    }

    @Test func aSearchGoesOnlyToTheRelaysThatListNIP50() async throws {
        let harness = try InformedPool([Self.searching, Self.plain])
        let sockets = try await harness.open()
        let search = Filter(kinds: [.textNote], search: "bicycle")

        let found = try await harness.pool.subscribe(to: [search], id: "search")

        #expect(try await sockets[0].nextClientMessage() == .request(subscriptionID: "search", filters: [search]))
        try await Self.expectNothingSent(on: sockets[1], in: harness.pool)
        withExtendedLifetime(found) {}
    }

    @Test func aFetchWithASearchReadsOnlyTheRelaysThatListNIP50() async throws {
        let harness = try InformedPool([Self.plain, Self.searching])
        let sockets = try await harness.open()
        let bicycle = try makeEvent("a red bicycle")

        let fetching = Task { try await harness.pool.fetch([Filter(kinds: [.textNote], search: "bicycle")]) }
        guard case .request(let id, let filters) = try await sockets[1].nextClientMessage() else {
            Issue.record("The relay that searches wasn't asked")
            return
        }
        #expect(filters.allSatisfy { $0.search == "bicycle" })
        sockets[1].deliver(.event(subscriptionID: id, bicycle))
        sockets[1].deliver(.endOfStoredEvents(subscriptionID: id))

        let page = try await fetching.value
        #expect(page.events == [bicycle])
        try await Self.expectNothingSent(on: sockets[0], in: harness.pool)
    }

    @Test func aSearchOnAPoolWithoutARelayThatSearchesEndsAtOnce() async throws {
        let harness = try InformedPool([Self.plain])
        let sockets = try await harness.open()

        let found = try await harness.pool.subscribe(to: [Filter(search: "bicycle")], id: "search")

        var updates = found.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(await updates.next() == nil)
        try await Self.expectNothingSent(on: sockets[0], in: harness.pool)
    }
}
