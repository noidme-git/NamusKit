import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Synchronization
import Testing

/// A relay a plan names that the pool has none for, such as one the app posted to and has since dropped: the pool
/// reaches it through a relay the app makes for that one publish, and never makes one for a relay it has.
extension PublishPlanTests {
    // MARK: Relays the pool has none for

    /// The URL of a relay no pool in these tests has, as one the app has since dropped.
    static let droppedURL = URL(string: "wss://dropped.example.net")!

    /// A pool of `members` that makes each relay it has none for through `maker`.
    func pool(of members: [RelayHarness], makingThrough maker: RelayMaker) -> RelayPool {
        RelayPool(relays: members.map(\.relay), makeRelay: maker.relay(for:), clock: ManualClock(), now: { fixedNow })
    }

    @Test func aRelayThePoolHasNoneForIsReachedThroughOneMadeForThePublishAndStoppedAfter() async throws {
        let member = RelayHarness(url: relayURL)
        let dropped = RelayHarness(url: Self.droppedURL)
        let maker = RelayMaker { [relay = dropped.relay] _ in relay }
        let pool = pool(of: [member], makingThrough: maker)
        await pool.start()
        let memberSocket = try await member.server.nextSocket()
        memberSocket.accept()
        let event = try makeEvent()

        let publishing = Task { await pool.publish(event, plan: PublishPlan(acceptance: .these([Self.droppedURL]))) }
        #expect(try await memberSocket.nextClientMessage() == .event(event))
        memberSocket.acknowledge(event)
        let droppedSocket = try await dropped.server.nextSocket()
        droppedSocket.accept()
        #expect(try await droppedSocket.nextClientMessage() == .event(event))
        droppedSocket.acknowledge(event)
        let result = await publishing.value

        #expect(result.verdict == .accepted)
        #expect(Set(result.outcomes.keys) == [relayURL, Self.droppedURL])
        #expect(maker.urls == [Self.droppedURL])
        #expect(dropped.relay.state == .closed(.stopped))
        #expect(await pool.relays.map(\.url) == [relayURL])
        await pool.stop()
    }

    @Test func aRelayMadeForAnEventItWouldRefuseIsNeverStarted() async throws {
        let dropped = RelayHarness(url: Self.droppedURL)
        let pool = pool(of: [], makingThrough: RelayMaker { [relay = dropped.relay] _ in relay })
        let expired = try makeEvent(tags: [.expiration(fixedNow.addingTimeInterval(-60))])

        let result = await pool.publish(expired, plan: PublishPlan(relays: [Self.droppedURL]))

        #expect(result.verdict == .refusedLocally(.expired))
        #expect(result.outcomes.isEmpty)
        #expect(dropped.server.sockets.isEmpty)
    }

    /// The pool doesn't send its relay an event the relay would refuse, here one larger than the message the pool
    /// assumes a relay takes. That relay is the pool's, so no relay of the app's making sends it either.
    @Test func aRelayThePoolHasIsNeverMadeAgainEvenWhenItIsntSentTheEvent() async throws {
        let maker = RelayMaker { RelayHarness(url: $0).relay }
        let pool = pool(of: [RelayHarness(url: relayURL)], makingThrough: maker)
        let content = String(repeating: "a", count: RelayPool.Configuration().assumedMessageLength)
        let tooLarge = try makeEvent(content)

        let result = await pool.publish(tooLarge, plan: PublishPlan(relays: [relayURL]))

        #expect(result.verdict == .refusedLocally(.tooLarge))
        #expect(result.outcomes.isEmpty)
        #expect(maker.urls.isEmpty)
    }
}

/// Makes relays for a pool, as an app makes those for relays the pool has none for, and records the URLs it made them
/// for.
final class RelayMaker: Sendable {
    private let make: @Sendable (URL) -> Relay
    private let made = Mutex<[URL]>([])

    init(_ make: @escaping @Sendable (URL) -> Relay) {
        self.make = make
    }

    /// The URLs it made relays for, in order.
    var urls: [URL] {
        made.withLock { $0 }
    }

    /// A relay for `url`, made as the maker was told.
    func relay(for url: URL) -> Relay {
        made.withLock { $0.append(url) }
        return make(url)
    }
}
