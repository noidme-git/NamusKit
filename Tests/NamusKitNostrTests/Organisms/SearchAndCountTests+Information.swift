import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A pool of one relay on a scripted server, whose information (NIP-11) a stub serves only once the test moves the
/// stub's clock past `delay`: until then the pool's read of it is under way. The pool's own clock, which its waits go
/// through, is the test's to move too; its date is ``fixedNow``.
struct SlowlyInformedPool {
    let stubClock = ManualClock()
    let poolClock = ManualClock()
    let delay: Duration
    let stub: StubServer
    let relay: RelayHarness
    let pool: RelayPool

    /// A pool of a relay publishing `document`, each answer `delay` after its request, logging to `log`.
    init(_ document: String, delay: Duration = .seconds(60), log: Log = .disabled) throws {
        let stubClock = stubClock
        self.delay = delay
        stub = StubServer(clock: stubClock) { _ in
            .text(document, headers: ["Content-Type": "application/nostr+json"]).delayed(by: delay)
        }
        let url = try #require(URL(string: "wss://\(stub.host)/"))
        relay = RelayHarness(url: url, log: log)
        pool = RelayPool(
            relays: [relay.relay],
            information: RelayInformationFetcher(route: stub.makeRoute(), clock: ManualClock(), now: { fixedNow }),
            clock: poolClock,
            now: { fixedNow },
            log: log
        )
    }

    /// The relay's URL.
    var url: URL {
        relay.relay.url
    }

    /// Starts the pool, which starts reading the relay's information, and returns the relay's socket once it's open.
    func open() async throws -> ScriptedSocket {
        await pool.start()
        let socket = try await relay.server.nextSocket()
        socket.accept()
        await relay.relay.waitUntil { $0 == .open }
        return socket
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
