import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

/// The outbox's own timer: after the clock moves, nothing but the timer runs what's due, so a wake that's missed or
/// set for the wrong moment fails these tests.
@Suite(.timeLimit(.minutes(1)))
struct OutboxTimerTests {
    @Test func theTimerSendsARefusedItemAgainAfterTheBackoff() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.finishSends()

        #expect(await outbox.nextWake == .seconds(1))
        clock.advance(by: .seconds(1))
        #expect(await eventually { server.sentIDs.count == 2 })
        await outbox.finishSends()

        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func theTimerWaitsOutARateLimit() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.rateLimited(retryAfter: .seconds(10))])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.finishSends()

        #expect(await outbox.nextWake == .seconds(10))
        clock.advance(by: .seconds(10))
        #expect(await eventually { server.sentIDs.count == 2 })
    }

    @Test func theTimerFailsAnItemAtItsDeadline() async throws {
        let clock = ManualClock()
        let outbox = makeOutbox([FakeTransport()], clock: clock)
        try await outbox.start()
        await outbox.add(item("1", expirationDate: testStartDate.addingTimeInterval(60)))
        await outbox.finishSends()

        #expect(await outbox.nextWake == .seconds(60))
        clock.advance(by: .seconds(60))
        #expect(await eventually { await outbox.state(of: "1", to: "ana") == .failed(.expired) })
        #expect(await outbox.nextWake == nil)
    }

    @Test func theTimerLooksAgainForATransportAfterTheBackoff() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.finishSends()

        server.setReachable(true)
        #expect(await outbox.nextWake == .seconds(1))
        clock.advance(by: .seconds(1))
        #expect(await eventually { server.sentIDs == ["1"] })
    }

    @Test func jitterShortensTheWait() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.refused])
        let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(300), jitter: 0.5)
        let policy = Outbox.Policy(backoff: backoff)
        let outbox = makeOutbox([server], policy: policy, clock: clock, randomUnit: { 1 })
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.finishSends()

        #expect(await outbox.nextWake == .milliseconds(500))
        clock.advance(by: .milliseconds(500))
        #expect(await eventually { server.sentIDs.count == 2 })
    }
}
