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

    @Test func aSendThatDoesntAnswerInTimeIsCancelledAndTheNextTransportTried() async throws {
        let clock = ManualClock()
        let stuck = FakeTransport()
        stuck.hold(answersCancellation: true)
        let server = FakeTransport()
        let outbox = makeOutbox([stuck, server], policy: Self.tenSecondPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await waitUntil { stuck.heldCount == 1 }

        clock.advance(by: .seconds(9))
        await Task.yield()
        #expect(server.sentIDs.isEmpty)

        clock.advance(by: .seconds(1))
        await waitUntil { server.sentIDs == ["1"] }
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
        await waitUntil { stuck.heldCount == 1 }

        clock.advance(by: .seconds(10))
        // The destination is free again, so the next item goes.
        await waitUntil { stuck.sentIDs == ["1", "2"] }

        #expect(await outbox.state(of: "1", to: "ana") == .sending)
    }
}
