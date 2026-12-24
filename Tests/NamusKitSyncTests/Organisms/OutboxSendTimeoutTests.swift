import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxSendTimeoutTests {
    private static let tenSecondPolicy: Outbox.Policy = {
        var policy = Outbox.Policy.exact
        policy.sendTimeout = .seconds(10)
        return policy
    }()

    /// The waits under way other than the outbox's own timer, which always waits for the item's deadline: the send's
    /// time limit, once it's set. The outbox's stopwatch starts with the clock, so its timer's mark is a clock offset.
    private func sendWaits(_ outbox: Outbox, on clock: ManualClock) async -> [Duration] {
        var waits = clock.pendingWaits
        if let wake = await outbox.nextWake, let timer = waits.firstIndex(of: wake - clock.now.offset) {
            waits.remove(at: timer)
        }
        return waits
    }

    @Test func aSendThatDoesntAnswerInTimeIsCancelledAndTheNextTransportTried() async throws {
        let clock = ManualClock()
        let stuck = FakeTransport()
        stuck.hold(answersCancellation: true)
        let server = FakeTransport()
        let outbox = makeOutbox([stuck, server], policy: Self.tenSecondPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        #expect(await eventually { stuck.heldCount == 1 })
        #expect(await eventually { await !sendWaits(outbox, on: clock).isEmpty })
        #expect(await sendWaits(outbox, on: clock) == [.seconds(10)])

        clock.advance(by: .seconds(9))
        // The send's time limit still waits its last second, so it can't have cut the send short.
        #expect(await sendWaits(outbox, on: clock) == [.seconds(1)])
        #expect(server.sentIDs.isEmpty)

        clock.advance(by: .seconds(1))
        #expect(await eventually { server.sentIDs == ["1"] })
        await outbox.finishSends()

        #expect(stuck.cancelledCount == 1)
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aTimedOutSendDoesntCountAsAnAttemptAndFreesItsDestination() async throws {
        let clock = ManualClock()
        let stuck = FakeTransport()
        stuck.hold(answersCancellation: true)
        var policy = Self.tenSecondPolicy
        policy.maximumAttempts = 1
        let outbox = makeOutbox([stuck], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.add(item("2"))
        #expect(await eventually { stuck.heldCount == 1 })

        clock.advance(by: .seconds(10))
        // The destination is free again, so the next item goes.
        #expect(await eventually { stuck.sentIDs == ["1", "2"] })

        #expect(await outbox.state(of: "1", to: "ana") == .sending)
    }
}
