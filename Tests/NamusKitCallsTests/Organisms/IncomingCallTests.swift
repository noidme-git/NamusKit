import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("Incoming calls", .timeLimit(.minutes(1)))
struct IncomingCallTests {
    @Test("A call that came in rings on the system's screen, its media prepared and not started until it's answered")
    func rings() async throws {
        let harness = Harness()
        let incoming = Harness.incoming("alex", hasVideo: true)
        let call = try await harness.ring(incoming)

        #expect(call.id == incoming.id)
        #expect(call.direction == .incoming)
        #expect(call.state == .incomingRinging)
        #expect(call.hasVideo)
        #expect(harness.center.calls == [call])
        #expect(harness.center.activeCall == nil, "a call ringing here isn't active yet")
        #expect(harness.system.records == [.reportedIncoming(incoming.id)])
        #expect(harness.media.commands == [.prepare(incoming.id)])
    }

    @Test("Reporting a call returns once its media is prepared, so what came with the call can go to the media")
    func reportWaitsForPreparedMedia() async throws {
        let harness = Harness()
        harness.media.holdsPrepares = true
        let incoming = Harness.incoming()
        let returns = Completions()
        let returned = returns.next()
        let report = Task {
            _ = try await harness.center.reportIncomingCall(incoming)
            returned()
        }
        #expect(await eventually {
            harness.media.isPreparing && harness.system.records.contains(.reportedIncoming(incoming.id))
        })
        await harness.center.systemRequests.waitUntilIdle()
        #expect(returns.count == 0)

        harness.media.finishPrepares()
        try await report.value
        #expect(returns.count == 1)
        #expect(harness.media.commands == [.prepare(incoming.id)])
    }

    @Test("Answering in the app connects the call, asks the system to answer and starts the media")
    func answerInApp() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        try harness.center.answer(call.id)
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: call.id) == .connecting)
        #expect(harness.center.activeCall?.id == call.id)
        #expect(harness.system.records.last == .requestedAnswer(call.id))
        #expect(harness.media.commands == [.prepare(call.id), .start(call.id, isMuted: false)])
    }

    @Test("Answering on the system's screen connects the call without asking the system again")
    func answerOnSystemScreen() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        #expect(harness.system.perform(.answer(call.id)))
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: call.id) == .connecting)
        #expect(harness.system.records == [.reportedIncoming(call.id)])
        #expect(harness.media.commands == [.prepare(call.id), .start(call.id, isMuted: false)])
    }

    @Test("The system following an answer made in the app succeeds and changes nothing")
    func answerEcho() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        try harness.center.answer(call.id)
        #expect(harness.system.perform(.answer(call.id)))
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: call.id) == .connecting)
        #expect(harness.media.commands == [.prepare(call.id), .start(call.id, isMuted: false)])
    }

    @Test("Answering twice in the app throws, as the call isn't ringing any more")
    func answerTwice() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        try harness.center.answer(call.id)
        #expect(throws: CallError.invalidTransition(from: .connecting, event: .answered)) {
            try harness.center.answer(call.id)
        }
    }

    @Test("Declining in the app ends the call as declined, asks the system to end it, and stops its prepared media")
    func declineInApp() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        let updates = harness.center.updates()
        try harness.center.end(call.id)
        await harness.center.waitUntilIdle()

        #expect(await collect(1, from: updates).first?.state == .ended(.declined))
        #expect(harness.system.records.last == .requestedEnd(call.id))
        #expect(harness.media.commands == [.prepare(call.id), .stop(call.id, .ended(.declined))])
    }

    @Test("Declining on the system's screen ends the call as declined, and the system isn't asked again")
    func declineOnSystemScreen() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        let updates = harness.center.updates()
        #expect(harness.system.perform(.end(call.id)))
        await harness.center.waitUntilIdle()

        #expect(await collect(1, from: updates).first?.state == .ended(.declined))
        #expect(harness.system.records == [.reportedIncoming(call.id)])
        #expect(harness.media.commands == [.prepare(call.id), .stop(call.id, .ended(.declined))])
    }

    @Test("Hanging up on the system's screen ends a connected call as hung up and stops its media")
    func hangUpOnSystemScreen() async throws {
        let harness = Harness()
        let call = try await harness.connectedIncomingCall()
        #expect(harness.system.perform(.end(call.id)))
        await harness.center.waitUntilIdle()

        #expect(harness.center.calls.isEmpty)
        #expect(harness.media.commands.last == .stop(call.id, .ended(.hungUp)))
        #expect(!harness.system.records.contains(.requestedEnd(call.id)))
    }

    @Test("The system ending a call the app ended already succeeds")
    func endEcho() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        try harness.center.end(call.id)
        #expect(harness.system.perform(.end(call.id)))
        #expect(harness.system.perform(.end(UUID())))
    }

    @Test("The caller cancelling ends the ringing call as hung up by them, reported to the system")
    func callerCancels() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        harness.center.reportEnded(call.id, reason: .remoteHungUp)
        await harness.center.waitUntilIdle()

        #expect(harness.center.calls.isEmpty)
        #expect(harness.system.records.last == .reportedEnded(call.id, .remoteHungUp))
        #expect(harness.media.commands == [.prepare(call.id), .stop(call.id, .ended(.remoteHungUp))])
    }

    @Test("Answered on another device: the call ends here with that reason")
    func answeredElsewhere() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        harness.center.reportEnded(call.id, reason: .answeredElsewhere)
        await harness.center.waitUntilIdle()

        #expect(harness.system.records.last == .reportedEnded(call.id, .answeredElsewhere))
    }

    @Test("A call a Focus silences ends as silenced, and the system, which never rang it, isn't told", arguments: [
        (CallError.filteredByFocus, CallEndReason.silenced),
        (CallError.filteredByBlockList, CallEndReason.silenced),
        (CallError.systemRefused(code: 1), CallEndReason.failed)
    ])
    func systemWontRing(_ error: CallError, _ reason: CallEndReason) async throws {
        let harness = Harness()
        harness.system.incomingResult = .failure(error)
        let incoming = Harness.incoming()
        let updates = harness.center.updates()

        await #expect(throws: error) { try await harness.center.reportIncomingCall(incoming) }
        await harness.center.waitUntilIdle()

        #expect(await collect(2, from: updates).map(\.state) == [.incomingRinging, .ended(reason)])
        #expect(harness.center.calls.isEmpty)
        #expect(harness.system.records == [.reportedIncoming(incoming.id)])
        #expect(harness.media.commands == [.prepare(incoming.id), .stop(incoming.id, .ended(reason))])
    }

    @Test("The same call reported twice rings once")
    func reportedTwice() async throws {
        let harness = Harness()
        let incoming = Harness.incoming()
        let first = try await harness.ring(incoming)
        let second = try await harness.ring(incoming)

        #expect(first == second)
        #expect(harness.center.calls.count == 1)
        #expect(harness.system.records == [.reportedIncoming(incoming.id)])
    }

    @Test("A late copy of a call that ended throws that it ended, and doesn't ring")
    func lateCopy() async throws {
        let harness = Harness()
        let incoming = Harness.incoming()
        let call = try await harness.ring(incoming)
        try harness.center.end(call.id)

        await #expect(throws: CallError.callEnded) { try await harness.center.reportIncomingCall(incoming) }
        #expect(harness.center.calls.isEmpty)
    }
}
