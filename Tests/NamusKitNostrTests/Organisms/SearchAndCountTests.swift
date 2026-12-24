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

/// Searching (NIP-50) and counting (NIP-45) through a pool: a search goes only to the relays that list NIP-50, as a
/// relay that doesn't search sends every event the rest of the filter matches; a count asks only the relays that list
/// NIP-45, and gives each one's number, whether it's an estimate, or why there's none.
@Suite(.timeLimit(.minutes(1)))
struct SearchAndCountTests {
    /// What a relay that counts and searches publishes about itself.
    static let searching = #"{"supported_nips":[1,11,45,50]}"#
    /// What a relay that counts but doesn't search publishes.
    static let counting = #"{"supported_nips":[1,11,45]}"#
    /// What a relay that does neither publishes.
    static let plain = #"{"supported_nips":[1,11]}"#

    /// The next message on `socket`, which must be a count: its subscription ID and filters.
    static func nextCount(on socket: ScriptedSocket) async throws -> (id: String, filters: [Filter]) {
        let message = try await socket.nextClientMessage()
        guard case .count(let id, let filters) = message else {
            Issue.record("Not a count: \(message)")
            throw CancellationError()
        }
        return (id, filters)
    }

    /// Checks that `socket` was sent nothing before a subscription made now, so nothing before it went out.
    static func expectNothingSent(on socket: ScriptedSocket, in pool: RelayPool) async throws {
        let probe = try await pool.subscribe(to: [Filter(kinds: [.metadata])], id: "probe")
        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "probe", filters: [Filter(kinds: [.metadata])]))
        withExtendedLifetime(probe) {}
    }

    // MARK: Search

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

    @Test func theFiltersWithoutASearchGoToTheRelaysThatDontSearchToo() async throws {
        let harness = try InformedPool([Self.searching, Self.plain])
        let sockets = try await harness.open()
        let search = Filter(kinds: [.textNote], search: "lamp")
        let reactions = Filter(kinds: [.reaction], tags: ["p": [bob.publicKey.hexEncodedString()]])

        let mixed = try await harness.pool.subscribe(to: [search, reactions], id: "mixed")

        #expect(try await sockets[0].nextClientMessage()
            == .request(subscriptionID: "mixed", filters: [search, reactions]))
        let probe = try await harness.pool.subscribe(to: [Filter(kinds: [.metadata])], id: "probe")
        #expect(try await sockets[1].nextClientMessage() == .request(subscriptionID: "mixed", filters: [reactions]))
        withExtendedLifetime((mixed, probe)) {}
    }

    @Test func aFetchReadsItsFiltersWithoutASearchFromTheRelaysThatDontSearchToo() async throws {
        let harness = try InformedPool([Self.searching, Self.plain])
        let sockets = try await harness.open()
        let lamp = try makeEvent("a lamp for sale", at: fixedNow.addingTimeInterval(-10))
        let like = try makeEvent("+", kind: .reaction, at: fixedNow.addingTimeInterval(-20))

        let fetching = Task {
            try await harness.pool.fetch([Filter(kinds: [.textNote], search: "lamp"), Filter(kinds: [.reaction])])
        }
        guard case .request(let searchingID, let searchingFilters) = try await sockets[0].nextClientMessage() else {
            Issue.record("The relay that searches wasn't asked")
            return
        }
        #expect(Set(searchingFilters.map(\.search)) == ["lamp", nil])
        sockets[0].deliver(.event(subscriptionID: searchingID, lamp))
        sockets[0].deliver(.endOfStoredEvents(subscriptionID: searchingID))
        guard case .request(let plainID, let plainFilters) = try await sockets[1].nextClientMessage() else {
            Issue.record("The relay that doesn't search wasn't asked")
            return
        }
        #expect(plainFilters == [Filter(kinds: [.reaction], limit: 200)])
        sockets[1].deliver(.event(subscriptionID: plainID, like))
        sockets[1].deliver(.endOfStoredEvents(subscriptionID: plainID))

        #expect(Set(try await fetching.value.events) == [lamp, like])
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

    @Test func aFetchOfASearchIsOnePageOfTheBestMatchesInTheRelaysOrder() async throws {
        let harness = try InformedPool([Self.searching])
        let socket = try await harness.open()[0]
        let search = Filter(kinds: [.textNote], search: "lamp")
        // The relay ranks its matches, best first, whatever their dates, and sends as many as the page asks.
        let best = try makeEvent("a lamp, the best match", at: fixedNow.addingTimeInterval(-40))
        let runnerUp = try makeEvent("a lamp, the runner-up", at: fixedNow.addingTimeInterval(-10))

        let fetching = Task { try await harness.pool.fetch([search], pageSize: 2) }
        guard case .request(let id, let filters) = try await socket.nextClientMessage() else {
            Issue.record("The relay that searches wasn't asked")
            return
        }
        #expect(filters == [Filter(kinds: [.textNote], limit: 2, search: "lamp")])
        socket.deliver(.event(subscriptionID: id, best))
        socket.deliver(.event(subscriptionID: id, runnerUp))
        socket.deliver(.endOfStoredEvents(subscriptionID: id))

        let page = try await fetching.value
        #expect(page.events == [best, runnerUp])
        #expect(page.next == nil)
    }

    @Test func aCursorGivenWithASearchIsRefused() async throws {
        let harness = try InformedPool([Self.searching])
        _ = try await harness.open()
        let search = Filter(kinds: [.textNote], search: "lamp")
        // A cursor for the search's own filters, as a search's page gave when searches were read by date.
        let cursor = FetchCursor(filtersDigest: FetchCursor.digest(of: [search]), until: 1_699_999_960, seen: [])

        await #expect(throws: NostrError.invalidCursor) {
            try await harness.pool.fetch([search], pageSize: 2, after: cursor)
        }
    }

    // MARK: Count

    @Test func aCountGivesEachRelaysNumberAndWhetherItsAnEstimate() async throws {
        let harness = try InformedPool([Self.counting, Self.searching])
        let urls = harness.urls
        let sockets = try await harness.open()
        let notes = Filter(kinds: [.textNote])
        let answers = [CountResult(count: 12), CountResult(count: 93_412_452, isApproximate: true)]

        let counting = Task { await harness.pool.count([notes]) }
        for (socket, answer) in zip(sockets, answers) {
            let (id, filters) = try await Self.nextCount(on: socket)
            #expect(filters == [notes])
            socket.deliver(.count(subscriptionID: id, answer))
        }

        let counts = await counting.value
        #expect(counts == [urls[0]: .success(answers[0]), urls[1]: .success(answers[1])])
    }

    @Test func aRelayThatDoesntListNIP45IsntAskedToCount() async throws {
        let harness = try InformedPool([Self.counting, Self.plain])
        let urls = harness.urls
        let sockets = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        let (id, _) = try await Self.nextCount(on: sockets[0])
        sockets[0].deliver(.count(subscriptionID: id, CountResult(count: 3)))

        let counts = await counting.value
        #expect(counts == [urls[0]: .success(CountResult(count: 3)), urls[1]: .failure(.unsupportedByRelay(nip: 45))])
        try await Self.expectNothingSent(on: sockets[1], in: harness.pool)
    }

    @Test func aCountWithASearchAsksOnlyTheRelaysThatSearchToo() async throws {
        let harness = try InformedPool([Self.searching, Self.counting])
        let urls = harness.urls
        let sockets = try await harness.open()
        let search = Filter(kinds: [.textNote], search: "bicycle")

        let counting = Task { await harness.pool.count([search]) }
        let (id, filters) = try await Self.nextCount(on: sockets[0])
        #expect(filters == [search])
        sockets[0].deliver(.count(subscriptionID: id, CountResult(count: 4)))

        let counts = await counting.value
        #expect(counts == [urls[0]: .success(CountResult(count: 4)), urls[1]: .failure(.unsupportedByRelay(nip: 50))])
        try await Self.expectNothingSent(on: sockets[1], in: harness.pool)
    }

    @Test func aRelayThatClosesACountDoesntCount() async throws {
        let harness = try InformedPool([Self.counting])
        let urls = harness.urls
        let sockets = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        let (id, _) = try await Self.nextCount(on: sockets[0])
        sockets[0].deliver(.closed(subscriptionID: id, reason: RelayReason("unsupported: COUNT is off")))

        #expect(await counting.value == [urls[0]: .failure(.unsupportedByRelay(nip: 45))])
    }

    @Test func aRelayThatAnswersACountWithANoticeDoesntCount() async throws {
        let harness = try InformedPool([Self.counting])
        let urls = harness.urls
        let sockets = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        _ = try await Self.nextCount(on: sockets[0])
        sockets[0].deliver(.notice("ERROR: bad msg: unknown cmd"))

        #expect(await counting.value == [urls[0]: .failure(.unsupportedByRelay(nip: 45))])
    }

    @Test func aRelayThatDoesntAnswerInTimeHasNoCount() async throws {
        let harness = try InformedPool([Self.counting])
        let urls = harness.urls
        let sockets = try await harness.open()
        let clock = harness.relays[0].clock

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        _ = try await Self.nextCount(on: sockets[0])
        #expect(await eventually { clock.pendingWaits.contains(.seconds(10)) })
        clock.advance(by: .seconds(10))

        #expect(await counting.value == [urls[0]: .failure(.noRelayAnswered)])
    }

    @Test func aRelayThatIsntConnectedHasNoCount() async throws {
        let harness = try InformedPool([Self.counting])
        let urls = harness.urls

        await harness.pool.start()

        #expect(await harness.pool.count([Filter(kinds: [.textNote])]) == [urls[0]: .failure(.noRelayAnswered)])
    }

    @Test func aCancelledCountGivesNoNumber() async throws {
        let harness = try InformedPool([Self.counting])
        let urls = harness.urls
        let sockets = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        let (id, _) = try await Self.nextCount(on: sockets[0])
        counting.cancel()

        #expect(await counting.value == [urls[0]: .failure(.cancelled)])
        // An answer that comes after is let go.
        sockets[0].deliver(.count(subscriptionID: id, CountResult(count: 1)))
    }
}
