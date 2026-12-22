import Foundation
import Testing
@testable import NamusKitCalls

@Suite("The system's rules")
struct SystemRulesTests {
    private static let incomingDomain = "test.incoming-call"
    private static let requestDomain = "test.request-transaction"

    @Test("Reporting an incoming call: shown, or shown already, succeeds; filters and refusals say why", arguments: [
        (nil, nil),
        (2, nil),
        (3, CallError.filteredByFocus),
        (4, CallError.filteredByBlockList),
        (0, CallError.systemRefused(code: 0)),
        (1, CallError.systemRefused(code: 1))
    ] as [(Int?, CallError?)])
    func reportingErrors(_ code: Int?, _ expected: CallError?) {
        let error = code.map { NSError(domain: Self.incomingDomain, code: $0) }
        #expect(CallError.reportingIncomingCall(failedWith: error, domain: Self.incomingDomain) == expected)
    }

    @Test("A report's error from another domain is a refusal, whatever its code", arguments: [2, 3, 4])
    func reportingErrorsFromElsewhere(_ code: Int) {
        let error = NSError(domain: NSCocoaErrorDomain, code: code)
        #expect(
            CallError.reportingIncomingCall(failedWith: error, domain: Self.incomingDomain)
                == .systemRefused(code: code)
        )
    }

    @Test("A refused request says why: an unknown call, too many calls, or the system's code", arguments: [
        (4, CallError.callNotFound),
        (7, CallError.busy),
        (6, CallError.systemRefused(code: 6))
    ])
    func requestErrors(_ code: Int, _ expected: CallError) {
        let error = NSError(domain: Self.requestDomain, code: code)
        #expect(CallError.request(failedWith: error, domain: Self.requestDomain) == expected)
    }

    @Test("A request's error from another domain is a refusal, whatever its code", arguments: [4, 7])
    func requestErrorsFromElsewhere(_ code: Int) {
        let error = NSError(domain: NSCocoaErrorDomain, code: code)
        #expect(CallError.request(failedWith: error, domain: Self.requestDomain) == .systemRefused(code: code))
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

    @Test("An end decided on this device is local; one the other side or the person's other devices sent isn't")
    func localReasons() {
        let fromElsewhere = CallEndReason.allCases.filter { !$0.isLocal }
        #expect(fromElsewhere == [.remoteHungUp, .remoteDeclined, .remoteBusy, .answeredElsewhere, .declinedElsewhere])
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

    @Test("A hold while a call that isn't the app's goes on is one for that call")
    func holdForPhoneCall() {
        let calls = [observed(ours), observed(phoneCall)]
        #expect(HeldCallRecovery.isHeldForOtherCall(ours, appCalls: [ours], observed: calls))
    }

    @Test("A hold for the app's own second call is the same whoever asked: not one for another call")
    func holdForAppsOwnCall() {
        let second = UUID()
        let calls = [observed(ours), observed(second)]
        #expect(!HeldCallRecovery.isHeldForOtherCall(ours, appCalls: [ours, second], observed: calls))
    }

    @Test("A hold with no other call going, or only ended ones, isn't one for another call")
    func holdWithNoOtherCall() {
        #expect(!HeldCallRecovery.isHeldForOtherCall(ours, appCalls: [ours], observed: [observed(ours)]))
        let calls = [observed(ours), observed(phoneCall, ended: true)]
        #expect(!HeldCallRecovery.isHeldForOtherCall(ours, appCalls: [ours], observed: calls))
    }

    // MARK: The system's held Accepts

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("An Accept is held until a margin before the system gives up, and not at all once that's passed")
    func answerWait() {
        #expect(HeldAnswers<Int>.wait(until: start.addingTimeInterval(30), now: start) == .seconds(25))
        #expect(HeldAnswers<Int>.wait(until: start.addingTimeInterval(3), now: start) == .zero)
        #expect(HeldAnswers<Int>.wait(until: start.addingTimeInterval(-10), now: start) == .zero)
    }

    @Test("A held Accept is let go as its call connects, with the connection's date")
    func answerLetGoOnConnect() {
        var answers = HeldAnswers<Int>()
        #expect(answers.hold(1, for: ours) == nil)
        #expect(answers.connect(ours, at: start) == 1)
        #expect(answers.release(ours) == nil, "let go once")
    }

    @Test("An Accept that comes after its call connected is let go at once, with the date it connected")
    func answerAfterConnect() {
        var answers = HeldAnswers<Int>()
        #expect(answers.connect(ours, at: start) == nil)
        #expect(answers.connectedDate(of: ours) == start)
    }

    @Test("A second Accept for a call replaces the first, which is let go")
    func answerTwice() {
        var answers = HeldAnswers<Int>()
        #expect(answers.hold(1, for: ours) == nil)
        #expect(answers.hold(2, for: ours) == 1)
        #expect(answers.connect(ours, at: start) == 2)
    }

    @Test("A call that ends fails its held Accept and forgets when it connected")
    func answerEnded() {
        var answers = HeldAnswers<Int>()
        _ = answers.connect(phoneCall, at: start)
        _ = answers.hold(1, for: ours)
        #expect(answers.end(ours) == 1)
        #expect(answers.end(phoneCall) == nil)
        #expect(answers.connectedDate(of: phoneCall) == nil)
    }

    @Test("A reset hands back every held Accept and forgets every call")
    func answersReset() {
        var answers = HeldAnswers<Int>()
        _ = answers.hold(1, for: ours)
        _ = answers.connect(phoneCall, at: start)
        #expect(answers.removeAll() == [1])
        #expect(answers.connectedDate(of: phoneCall) == nil)
        #expect(answers.release(ours) == nil)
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
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        queue.enqueue {
            arrival.yield()
            await gate.wait()
            await order.record("passed the gate")
        }
        queue.enqueue { await order.begin(1) }
        // The first job is at the gate: what the queue holds runs after the gate opens, in order.
        for await _ in arrivals { break }
        await order.record("opening")
        gate.open()
        await queue.waitUntilIdle()
        #expect(await order.events == ["opening", "passed the gate", "begin 1"])
    }
}

private actor OrderRecorder {
    private(set) var events: [String] = []

    func record(_ event: String) {
        events.append(event)
    }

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

    @Test("With end, answering a second call keeps audio on between the two")
    func noAudioBounceOnEndAndAnswer() async throws {
        let media = FakeMediaEngine()
        let center = CallCenter(
            system: InAppCallSystem(),
            media: media,
            policy: CallCenter.Policy(callWaiting: .endActiveCall)
        )
        let first = try await center.startCall(to: CallHandle("a"))
        center.reportAnswered(first.id)
        center.reportConnected(first.id)
        let second = try await center.reportIncomingCall(Harness.incoming())
        try center.answer(second.id)
        await center.waitUntilIdle()

        #expect(center.calls.map(\.id) == [second.id])
        #expect(media.commands.filter { $0 == .startAudio || $0 == .stopAudio } == [.startAudio])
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
