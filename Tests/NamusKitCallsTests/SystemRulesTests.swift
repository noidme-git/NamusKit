import Foundation
import Testing
@testable import NamusKitCalls

@Suite("The system's rules")
struct SystemRulesTests {
    @Test("Reporting an incoming call: shown, or shown already, succeeds; filters and refusals say why", arguments: [
        (nil, nil),
        (2, nil),
        (3, CallError.filteredByFocus),
        (4, CallError.filteredByBlockList),
        (0, CallError.systemRefused(code: 0)),
        (1, CallError.systemRefused(code: 1))
    ] as [(Int?, CallError?)])
    func reportingErrors(_ code: Int?, _ expected: CallError?) {
        #expect(CallError.reportingIncomingCall(failedWith: code) == expected)
    }

    @Test("A refused request says why: an unknown call, too many calls, or the system's code", arguments: [
        (4, CallError.callNotFound),
        (7, CallError.busy),
        (6, CallError.systemRefused(code: 6))
    ])
    func requestErrors(_ code: Int, _ expected: CallError) {
        #expect(CallError.request(failedWith: code) == expected)
    }

    @Test("A call the system won't ring for a Focus or a block ends silenced; for anything else, failed")
    func unshownReasons() {
        #expect(CallError.filteredByFocus.endReasonForUnshownCall == .silenced)
        #expect(CallError.filteredByBlockList.endReasonForUnshownCall == .silenced)
        #expect(CallError.systemRefused(code: 0).endReasonForUnshownCall == .failed)
    }

    @Test("How the system's recent calls show each end reason")
    func endReasons() {
        let expected: [CallEndReason: SystemEndReason] = [
            .hungUp: .remoteEnded,
            .declined: .remoteEnded,
            .remoteHungUp: .remoteEnded,
            .remoteDeclined: .remoteEnded,
            .remoteBusy: .remoteEnded,
            .busy: .unanswered,
            .unanswered: .unanswered,
            .silenced: .unanswered,
            .couldNotConnect: .failed,
            .connectionLost: .failed,
            .failed: .failed,
            .answeredElsewhere: .answeredElsewhere,
            .declinedElsewhere: .declinedElsewhere
        ]
        #expect(expected.count == CallEndReason.allCases.count)
        for reason in CallEndReason.allCases {
            #expect(SystemEndReason(reason) == expected[reason], "\(reason)")
        }
    }

    @Test("Only the person here ending a call counts as local")
    func localReasons() {
        let local = CallEndReason.allCases.filter(\.isLocal)
        #expect(local == [.hungUp, .declined])
    }

    @Test("An error's log line has its case and safe details only")
    func logDescriptions() {
        #expect(CallError.systemRefused(code: 7).logDescription == "CallError.systemRefused 7")
        #expect(CallError.busy.logDescription == "CallError.busy")
        #expect(
            CallError.invalidTransition(from: .connected, event: .answered).logDescription
                == "CallError.invalidTransition connected answered"
        )
        #expect(
            CallError.invalidTransition(from: .ended(.failed), event: .ended(.hungUp)).logDescription
                == "CallError.invalidTransition ended(failed) ended(hungUp)"
        )
    }

    // MARK: Calls the system held for another call

    private let ours = UUID()
    private let phoneCall = UUID()

    private func observed(_ id: UUID, ended: Bool = false, onHold: Bool = false) -> HeldCallRecovery.ObservedCall {
        HeldCallRecovery.ObservedCall(id: id, hasEnded: ended, isOnHold: onHold)
    }

    @Test("A call the system held comes off hold once the other call has ended")
    func resumesAfterOtherEnds() {
        let calls = [observed(ours, onHold: true), observed(phoneCall, ended: true)]
        #expect(HeldCallRecovery.callsToResume(systemHeld: [ours], observed: calls) == [ours])
    }

    @Test("While another call goes on, the held call stays held")
    func staysHeldWhileOtherGoes() {
        let calls = [observed(ours, onHold: true), observed(phoneCall)]
        #expect(HeldCallRecovery.callsToResume(systemHeld: [ours], observed: calls).isEmpty)
    }

    @Test("A held call the system gave back already, or that ended, isn't touched")
    func leavesResumedAndEnded() {
        let given = [observed(ours), observed(phoneCall, ended: true)]
        #expect(HeldCallRecovery.callsToResume(systemHeld: [ours], observed: given).isEmpty)
        let ended = [observed(ours, ended: true, onHold: true)]
        #expect(HeldCallRecovery.callsToResume(systemHeld: [ours], observed: ended).isEmpty)
    }

    @Test("A call the app held itself isn't taken off hold")
    func leavesAppHolds() {
        let calls = [observed(ours, onHold: true)]
        #expect(HeldCallRecovery.callsToResume(systemHeld: [], observed: calls).isEmpty)
    }

    // MARK: Ordering

    @Test("A serial queue runs its jobs one at a time, in order, each to its end")
    func serialQueueOrder() async {
        let queue = SerialQueue()
        let order = OrderRecorder()
        for index in 0..<20 {
            queue.enqueue {
                await order.begin(index)
                await Task.yield()
                await order.end(index)
            }
        }
        await queue.waitUntilIdle()
        #expect(await order.events == (0..<20).flatMap { ["begin \($0)", "end \($0)"] })
    }

    @Test("A gate holds jobs until it opens, then lets every job through")
    func gate() async {
        let gate = Gate()
        let queue = SerialQueue()
        let order = OrderRecorder()
        queue.enqueue { await gate.wait() }
        queue.enqueue { await order.begin(1) }
        await Task.yield()
        #expect(await order.events.isEmpty)
        gate.open()
        await queue.waitUntilIdle()
        #expect(await order.events == ["begin 1"])
    }
}

private actor OrderRecorder {
    private(set) var events: [String] = []

    func begin(_ index: Int) {
        events.append("begin \(index)")
    }

    func end(_ index: Int) {
        events.append("end \(index)")
    }
}

@MainActor
@Suite("A call system with no call screen", .timeLimit(.minutes(1)))
struct InAppCallSystemTests {
    @Test("Audio starts with the first call and stops after the last one ends")
    func audioFollowsCalls() async throws {
        let system = InAppCallSystem()
        let media = FakeMediaEngine()
        let center = CallCenter(system: system, media: media, policy: CallCenter.Policy(callWaiting: .holdActiveCall))

        let first = try await center.startCall(to: CallHandle("a"))
        center.reportAnswered(first.id)
        center.reportConnected(first.id)
        let second = try await center.reportIncomingCall(Harness.incoming())
        try center.answer(second.id)
        await center.waitUntilIdle()
        #expect(media.commands.filter { $0 == .startAudio }.count == 1)

        try center.end(second.id)
        await center.waitUntilIdle()
        #expect(!media.commands.contains(.stopAudio))

        center.reportEnded(first.id, reason: .remoteHungUp)
        await center.waitUntilIdle()
        #expect(media.commands.last == .stopAudio)
    }

    @Test("Every incoming call rings, and every push with no call is done at once")
    func takesEverything() async throws {
        let system = InAppCallSystem()
        let center = CallCenter(system: system, media: FakeMediaEngine())
        let call = try await center.reportIncomingCall(Harness.incoming())
        #expect(call.state == .incomingRinging)

        let done = Flag()
        system.reportDiscardedCall { done.isSet = true }
        #expect(done.isSet)
    }
}

@MainActor
private final class Flag {
    var isSet = false
}
