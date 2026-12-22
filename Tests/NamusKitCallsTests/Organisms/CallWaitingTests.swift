import Foundation
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("Several calls", .timeLimit(.minutes(1)))
struct CallWaitingTests {
    static func policy(_ callWaiting: CallCenter.CallWaiting) -> CallCenter.Policy {
        CallCenter.Policy(callWaiting: callWaiting)
    }

    // MARK: Off

    @Test("Without call waiting, a call that comes in during another is turned away as busy and never rings")
    func offTurnsAwayIncoming() async throws {
        let harness = Harness(policy: Self.policy(.off))
        let first = try await harness.connectedOutgoingCall()
        let second = Harness.incoming()

        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(second) }
        #expect(harness.center.calls.map(\.id) == [first.id])
        #expect(!harness.system.records.contains(.reportedIncoming(second.id)))
    }

    @Test("A call the signalling brings while busy comes through once, ended as busy, and so is turned away again")
    func busySignalPublishesOnce() async throws {
        let harness = Harness(policy: Self.policy(.off))
        _ = try await harness.connectedOutgoingCall()
        let second = Harness.incoming()
        let updates = harness.center.updates()

        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(second) }
        let turnedAway = await collect(1, from: updates).first
        #expect(turnedAway?.id == second.id)
        #expect(turnedAway?.state == .ended(.busy))
        #expect(turnedAway?.endedDate == testStartDate)

        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(second) }
        await harness.center.waitUntilIdle()
        #expect(!harness.system.records.contains(.reportedEnded(second.id, .busy)), "the system never had it")
    }

    @Test("A policy changed while a call is under way applies to the next call")
    func policyChangeAppliesToNextCall() async throws {
        let harness = Harness(policy: Self.policy(.off))
        let first = try await harness.connectedOutgoingCall()
        harness.center.policy.callWaiting = .holdActiveCall

        let second = try await harness.ring()
        #expect(second.state == .incomingRinging)
        #expect(harness.state(of: first.id) == .connected)
    }

    @Test("Without call waiting, a call that comes in while one rings here is turned away too")
    func offTurnsAwayWhileRinging() async throws {
        let harness = Harness(policy: Self.policy(.off))
        _ = try await harness.ring()
        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(Harness.incoming()) }
    }

    @Test("Without call waiting, starting a call during another throws busy and changes nothing")
    func offRefusesStart() async throws {
        let harness = Harness(policy: Self.policy(.off))
        let first = try await harness.connectedIncomingCall()

        await #expect(throws: CallError.busy) { try await harness.center.startCall(to: CallHandle("other")) }
        #expect(harness.center.calls.map(\.id) == [first.id])
        #expect(harness.state(of: first.id) == .connected)
    }

    @Test("Once the call ends, the next one rings")
    func ringsAfterEnd() async throws {
        let harness = Harness(policy: Self.policy(.off))
        let first = try await harness.connectedOutgoingCall()
        try harness.center.end(first.id)
        let second = try await harness.ring()
        #expect(second.state == .incomingRinging)
    }

    // MARK: Hold the active call

    @Test("With hold, a call that comes in during another rings, and the first stays active until it's answered")
    func holdRingsSecond() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        let first = try await harness.connectedOutgoingCall()
        let second = try await harness.ring()

        #expect(second.state == .incomingRinging)
        #expect(harness.state(of: first.id) == .connected)
        #expect(harness.center.activeCall?.id == first.id)
    }

    @Test("With hold, answering the second call puts the first on hold, its media and the system's screen too")
    func holdOnAnswer() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        let first = try await harness.connectedOutgoingCall()
        let second = try await harness.ring()
        try harness.center.answer(second.id)
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: first.id) == .held)
        #expect(harness.state(of: second.id) == .connecting)
        #expect(harness.center.activeCall?.id == second.id)
        // The answer goes to the system first, so it keeps the audio on between the calls.
        #expect(harness.system.records.suffix(2) == [.requestedAnswer(second.id), .requestedHold(first.id, true)])
        #expect(harness.media.commands.suffix(2) == [.setHeld(first.id, true), .start(second.id, isMuted: false)])
    }

    @Test("With hold, resuming the held call puts the other on hold: the person switches between them")
    func holdSwaps() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        let first = try await harness.connectedOutgoingCall()
        let second = try await harness.connectedIncomingCall()
        #expect(harness.state(of: first.id) == .held)

        try harness.center.setHeld(false, for: first.id)
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: first.id) == .connected)
        #expect(harness.state(of: second.id) == .held)
        #expect(harness.center.activeCall?.id == first.id)
        #expect(harness.media.commands.suffix(2) == [.setHeld(second.id, true), .setHeld(first.id, false)])
    }

    @Test("With hold, starting a call puts the active one on hold")
    func holdOnStart() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        let first = try await harness.connectedIncomingCall()
        let second = try await harness.startCall(to: "other")

        #expect(harness.state(of: first.id) == .held)
        #expect(harness.center.activeCall?.id == second.id)
    }

    @Test("With hold, a third call is turned away as busy")
    func holdTurnsAwayThird() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        _ = try await harness.connectedOutgoingCall()
        _ = try await harness.connectedIncomingCall()

        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(Harness.incoming()) }
        await #expect(throws: CallError.busy) { try await harness.center.startCall(to: CallHandle("third")) }
    }

    @Test("With hold, a call that comes in while another rings here is turned away")
    func holdOneRingingAtATime() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        _ = try await harness.connectedOutgoingCall()
        _ = try await harness.ring()
        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(Harness.incoming()) }
    }

    @Test("With hold, the held call goes on when the active one ends, still held until it's resumed")
    func heldStaysHeld() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        let first = try await harness.connectedOutgoingCall()
        let second = try await harness.connectedIncomingCall()
        harness.center.reportEnded(second.id, reason: .remoteHungUp)

        #expect(harness.center.calls.map(\.id) == [first.id])
        #expect(harness.state(of: first.id) == .held)
        #expect(harness.center.activeCall == nil)
    }

    @Test("With hold, a call still ringing at the other end can't be held: resuming another ends it")
    func holdEndsRingingOutgoing() async throws {
        let harness = Harness(policy: Self.policy(.holdActiveCall))
        let first = try await harness.connectedIncomingCall()
        let ringingOut = try await harness.startCall(to: "other")
        #expect(harness.state(of: first.id) == .held)

        try harness.center.setHeld(false, for: first.id)
        await harness.center.waitUntilIdle()

        #expect(harness.center.call(ringingOut.id) == nil)
        #expect(harness.system.records.contains(.requestedEnd(ringingOut.id)))
        #expect(harness.state(of: first.id) == .connected)
    }

    @Test(
        "Resuming a held call leaves a call ringing here ringing",
        arguments: [CallCenter.CallWaiting.holdActiveCall, .endActiveCall]
    )
    func resumeLeavesRingingCall(_ callWaiting: CallCenter.CallWaiting) async throws {
        let harness = Harness(policy: Self.policy(callWaiting))
        let first = try await harness.connectedOutgoingCall()
        try harness.center.setHeld(true, for: first.id)
        let ringing = try await harness.ring()

        try harness.center.setHeld(false, for: first.id)
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: first.id) == .connected)
        #expect(harness.state(of: ringing.id) == .incomingRinging)
        #expect(!harness.system.records.contains(.requestedEnd(ringing.id)))
    }

    @Test(
        "A start the system refuses leaves the call under way as it was",
        arguments: [CallCenter.CallWaiting.holdActiveCall, .endActiveCall]
    )
    func refusedStartLeavesActiveCall(_ callWaiting: CallCenter.CallWaiting) async throws {
        let harness = Harness(policy: Self.policy(callWaiting))
        let first = try await harness.connectedIncomingCall()
        harness.system.startError = .systemRefused(code: 6)

        await #expect(throws: CallError.systemRefused(code: 6)) {
            try await harness.center.startCall(to: CallHandle("other"))
        }
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: first.id) == .connected)
        #expect(harness.center.activeCall?.id == first.id)
        #expect(!harness.system.records.contains(.requestedHold(first.id, true)))
        #expect(!harness.system.records.contains(.requestedEnd(first.id)))
        #expect(!harness.media.commands.contains(.setHeld(first.id, true)))
        #expect(!harness.media.commands.contains(.stop(first.id, .ended(.hungUp))))
    }

    // MARK: End the active call

    @Test("With end, answering the second call hangs up the first")
    func endOnAnswer() async throws {
        let harness = Harness(policy: Self.policy(.endActiveCall))
        let first = try await harness.connectedOutgoingCall()
        let second = try await harness.ring()
        let updates = harness.center.updates()
        try harness.center.answer(second.id)
        await harness.center.waitUntilIdle()

        let changes = await collect(2, from: updates)
        #expect(changes.map(\.id) == [second.id, first.id])
        #expect(changes.last?.state == .ended(.hungUp))
        #expect(harness.center.calls.map(\.id) == [second.id])
        #expect(harness.system.records.contains(.requestedEnd(first.id)))
        #expect(harness.media.commands.contains(.stop(first.id, .ended(.hungUp))))
    }

    @Test("With end, starting a call hangs up the active one")
    func endOnStart() async throws {
        let harness = Harness(policy: Self.policy(.endActiveCall))
        let first = try await harness.connectedIncomingCall()
        let second = try await harness.startCall(to: "other")

        #expect(harness.center.call(first.id) == nil)
        #expect(harness.center.calls.map(\.id) == [second.id])
    }
}
