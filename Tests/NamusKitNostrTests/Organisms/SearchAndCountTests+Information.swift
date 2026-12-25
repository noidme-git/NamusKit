import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A pool of one relay on a scripted server, whose information (NIP-11) a stub serves only once the test moves the
/// stub's clock past `delay`: until then the pool's read of it is under way. Beside it, the pool may have relays whose
/// information comes at once. The pool's own clock, which its waits go through, is the test's to move too; its date is
/// ``fixedNow``.
struct SlowlyInformedPool {
    let stubClock = ManualClock()
    let poolClock = ManualClock()
    let delay: Duration
    let stub: StubServer
    let relay: RelayHarness
    /// The relays beside the slow one, whose information comes at once, in the order of their documents.
    let others: [RelayHarness]
    /// The stubs that serve the other relays' information, kept alive as long as the pool.
    private let otherStubs: [InformedRelay]
    let pool: RelayPool

    /// A pool of a relay publishing `document`, each answer `delay` after its request, and of a relay publishing each
    /// of `others` at once, logging to `log`.
    init(
        _ document: String,
        delay: Duration = .seconds(60),
        beside others: [String] = [],
        log: Log = .disabled
    ) throws {
        let stubClock = stubClock
        self.delay = delay
        stub = StubServer(clock: stubClock) { _ in
            .text(document, headers: ["Content-Type": "application/nostr+json"]).delayed(by: delay)
        }
        let url = try #require(URL(string: "wss://\(stub.host)/"))
        relay = RelayHarness(url: url, log: log)
        otherStubs = try others.map { try InformedRelay($0) }
        self.others = otherStubs.map { RelayHarness(url: $0.url, log: log) }
        pool = RelayPool(
            relays: [relay.relay] + self.others.map(\.relay),
            information: RelayInformationFetcher(route: stub.makeRoute(), clock: ManualClock(), now: { fixedNow }),
            clock: poolClock,
            now: { fixedNow },
            log: log
        )
    }

    /// The slow relay's URL.
    var url: URL {
        relay.relay.url
    }

    /// Starts the pool, which starts reading the relays' information, and returns the slow relay's socket once every
    /// relay's is open.
    func open() async throws -> ScriptedSocket {
        try await openAll()[0]
    }

    /// Starts the pool, which starts reading the relays' information, and returns each relay's socket, the slow one's
    /// first, once each is open.
    func openAll() async throws -> [ScriptedSocket] {
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for harness in [relay] + others {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }
        return sockets
    }

    /// Lets the information come: moves the stub's clock past the delay once the stub waits on it.
    func answer() async {
        #expect(await eventually { stubClock.pendingWaits.contains(delay) })
        stubClock.advance(by: delay)
    }
}

/// How long a search and a count wait for what a relay publishes about itself: for a read under way at most the
/// pool's ``RelayPool/Configuration/storedEventsTimeout``, and no longer once the task is cancelled; a relay whose
/// information hasn't come by then counts as one that lists neither NIP.
extension SearchAndCountTests {
    @Test func aSearchWaitsForARelaysInformationNoLongerThanTheStoredEventsTimeout() async throws {
        let harness = try SlowlyInformedPool(Self.searching)
        let socket = try await harness.open()

        let searching = Task { try await harness.pool.subscribe(to: [Filter(search: "lamp")], id: "search") }
        #expect(await eventually { harness.poolClock.pendingWaits.contains(.seconds(10)) })
        harness.poolClock.advance(by: .seconds(10))

        // Its information unread, the relay counts as one that doesn't search.
        var updates = try await searching.value.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(await updates.next() == nil)
        await harness.answer()
        try await Self.expectNothingSent(on: socket, in: harness.pool)
    }

    @Test func aCountWaitsForARelaysInformationNoLongerThanTheStoredEventsTimeout() async throws {
        let harness = try SlowlyInformedPool(Self.counting)
        _ = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        #expect(await eventually { harness.poolClock.pendingWaits.contains(.seconds(10)) })
        harness.poolClock.advance(by: .seconds(10))

        #expect(await counting.value == [harness.url: .failure(.unsupportedByRelay(nip: 45))])
        await harness.answer()
    }

    @Test func aCountCancelledWhileARelaysInformationIsReadGivesNoNumberAtOnce() async throws {
        let harness = try SlowlyInformedPool(Self.counting)
        _ = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        #expect(await eventually { harness.poolClock.pendingWaits.contains(.seconds(10)) })
        counting.cancel()

        #expect(await counting.value == [harness.url: .failure(.cancelled)])
        await harness.answer()
    }
}
