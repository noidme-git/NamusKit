import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("Time limits", .timeLimit(.minutes(1)))
struct TimeoutTests {
    let policy = CallCenter.Policy(
        outgoingRingTimeout: .seconds(60),
        incomingRingTimeout: .seconds(45),
        connectTimeout: .seconds(20),
        reconnectTimeout: .seconds(10)
    )

    @Test("This device's call that nobody answers ends as unanswered after the outgoing ring time")
    func outgoingRingTimesOut() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.startCall()
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(60))

        let ended = await harness.advance(by: .seconds(60), untilEnded: call.id)

        #expect(ended?.state == .ended(.unanswered))
        #expect(ended?.endedDate == harness.date(after: .seconds(60)))
        #expect(harness.system.records.last == .reportedEnded(call.id, .unanswered))
        #expect(harness.media.commands.last == .stop(call.id, .ended(.unanswered)))
    }

    @Test("A call ringing here that nobody answers ends as unanswered after the incoming ring time")
    func incomingRingTimesOut() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.ring()
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(45))

        let ended = await harness.advance(by: .seconds(45), untilEnded: call.id)

        #expect(ended?.state == .ended(.unanswered))
        #expect(harness.system.records.last == .reportedEnded(call.id, .unanswered))
        #expect(harness.media.commands == [.prepare(call.id), .stop(call.id, .ended(.unanswered))])
    }

    @Test("The ring time hasn't run out a moment before its end")
    func ringNotYetOver() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.ring()
        await harness.clock.waitForSleepers(count: 1)
        await harness.advance(by: .seconds(44))
        // The ring's limit still sleeps until 45 s, so nothing has ended the call; a second later it does.
        #expect(harness.clock.nextDeadline == TestInstant(offset: .seconds(45)))
        #expect(harness.state(of: call.id) == .incomingRinging)
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(45))

        let ended = await harness.advance(by: .seconds(1), untilEnded: call.id)
        #expect(ended?.state == .ended(.unanswered))
    }

    @Test("An answered call that doesn't connect in time ends as couldNotConnect, its time counted from the answer")
    func connectTimesOut() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.ring()
        harness.clock.advance(by: .seconds(30))
        try harness.center.answer(call.id)
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(50))

        let ended = await harness.advance(by: .seconds(20), untilEnded: call.id)

        #expect(ended?.state == .ended(.couldNotConnect))
        #expect(harness.system.records.last == .reportedEnded(call.id, .couldNotConnect))
        #expect(harness.media.commands.last == .stop(call.id, .ended(.couldNotConnect)))
    }

    @Test("Answering replaces the ring time with the connect time, so the ring's end doesn't end the call")
    func answerReplacesRingTime() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.ring()
        harness.clock.advance(by: .seconds(40))
        try harness.center.answer(call.id)

        let ended = await harness.advance(by: .seconds(20), untilEnded: call.id)

        // At 45 s the ring time would have ended it as unanswered; the connect time ends it at 60 s instead.
        #expect(ended?.state == .ended(.couldNotConnect))
        #expect(ended?.endedDate == harness.date(after: .seconds(60)))
    }

    @Test("A connected call has no time limit")
    func connectedHasNone() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.connectedOutgoingCall()
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
        await harness.advance(by: .seconds(3_600))
        #expect(harness.state(of: call.id) == .connected)
    }

    @Test("A call that loses its connection and doesn't get it back ends as connectionLost")
    func reconnectTimesOut() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.connectedIncomingCall()
        harness.center.reportConnectionLost(call.id)
        #expect(harness.state(of: call.id) == .reconnecting)
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(10))

        let ended = await harness.advance(by: .seconds(10), untilEnded: call.id)

        #expect(ended?.state == .ended(.connectionLost))
        #expect(harness.system.records.last == .reportedEnded(call.id, .connectionLost))
    }

    @Test("Getting the connection back in time clears the reconnect limit, and a later drop starts a fresh one")
    func reconnects() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.connectedIncomingCall()
        harness.center.reportConnectionLost(call.id)
        await harness.advance(by: .seconds(9))
        harness.center.reportConnected(call.id)
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
        await harness.advance(by: .seconds(5))
        #expect(harness.state(of: call.id) == .connected)

        harness.center.reportConnectionLost(call.id)
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(24))
    }

    @Test("A call on hold waits however long it's held, and its reconnect time starts again as it's resumed")
    func holdPausesLimits() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.connectedIncomingCall()
        harness.center.reportConnectionLost(call.id)
        try harness.center.setHeld(true, for: call.id)
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
        await harness.advance(by: .seconds(600))
        #expect(harness.state(of: call.id) == .held)

        try harness.center.setHeld(false, for: call.id)
        #expect(harness.state(of: call.id) == .reconnecting)
        #expect(harness.center.timeoutDeadline(for: call.id) == .seconds(610))
    }

    @Test("A call that ends clears its time limit")
    func endClears() async throws {
        let harness = Harness(policy: policy)
        let call = try await harness.ring()
        try harness.center.end(call.id)
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
        await harness.advance(by: .seconds(45))
        #expect(harness.system.records == [.reportedIncoming(call.id), .requestedEnd(call.id)])
    }
}
