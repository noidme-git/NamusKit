import Foundation
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("Outgoing calls", .timeLimit(.minutes(1)))
struct OutgoingCallTests {
    @Test("Starting a call rings it, asks the system to start it, then starts its media")
    func startRings() async throws {
        let harness = Harness()
        let call = try await harness.startCall(to: "sam")

        #expect(call.direction == .outgoing)
        #expect(call.state == .outgoingRinging)
        #expect(call.handle == CallHandle("sam"))
        #expect(call.displayName == "sam")
        #expect(harness.center.calls.map(\.id) == [call.id])
        #expect(harness.center.activeCall?.id == call.id)
        #expect(harness.system.records == [.requestedStart(call.id)])
        #expect(harness.media.commands == [.start(call.id, isMuted: false)])
    }

    @Test("A call started with the app's own identifier keeps it, on the system's screen too")
    func startsWithGivenID() async throws {
        let harness = Harness()
        let id = UUID()
        let call = try await harness.center.startCall(id: id, to: CallHandle("sam"))

        #expect(call.id == id)
        #expect(harness.center.call(id)?.state == .outgoingRinging)
        #expect(harness.system.records == [.requestedStart(id)])
    }

    @Test("Starting a call with the identifier of one that's live, or ended lately, throws and changes nothing")
    func refusesTakenID() async throws {
        let harness = Harness(policy: CallCenter.Policy(callWaiting: .holdActiveCall))
        let live = try await harness.startCall()
        await #expect(throws: CallError.callAlreadyExists) {
            try await harness.center.startCall(id: live.id, to: CallHandle("other"))
        }
        #expect(harness.center.calls.map(\.id) == [live.id])

        try harness.center.end(live.id)
        await #expect(throws: CallError.callAlreadyExists) {
            try await harness.center.startCall(id: live.id, to: CallHandle("other"))
        }
        #expect(harness.center.calls.isEmpty)
    }

    @Test("The other side answering moves the call to connecting and tells the system")
    func remoteAnswer() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        harness.center.reportAnswered(call.id)
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: call.id) == .connecting)
        #expect(harness.system.records.last == .reportedConnecting(call.id))
    }

    @Test("Connecting sets the connected date once, and the system's timer starts from it")
    func connects() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        harness.center.reportAnswered(call.id)
        harness.clock.advance(by: .seconds(3))
        harness.center.reportConnected(call.id)
        harness.center.reportConnectionLost(call.id)
        harness.clock.advance(by: .seconds(4))
        harness.center.reportConnected(call.id)
        await harness.center.waitUntilIdle()

        let connected = try #require(harness.center.call(call.id))
        #expect(connected.state == .connected)
        #expect(connected.connectedDate == harness.date(after: .seconds(3)))
        let connectedReports = harness.system.records.filter {
            if case .reportedConnected = $0 { true } else { false }
        }
        #expect(connectedReports == [.reportedConnected(call.id, harness.date(after: .seconds(3)))])
    }

    @Test("Hanging up ends the call, asks the system to end it and stops its media")
    func hangUp() async throws {
        let harness = Harness()
        let call = try await harness.connectedOutgoingCall()
        let updates = harness.center.updates()
        try harness.center.end(call.id)
        await harness.center.waitUntilIdle()

        let ended = await collect(1, from: updates).first
        #expect(ended?.state == .ended(.hungUp))
        #expect(ended?.endedDate == testStartDate)
        #expect(harness.center.calls.isEmpty)
        #expect(harness.center.activeCall == nil)
        #expect(harness.system.records.last == .requestedEnd(call.id))
        #expect(harness.media.commands.last == .stop(call.id, .ended(.hungUp)))
    }

    @Test("Cancelling a call that still rings ends it as hung up")
    func cancelWhileRinging() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        try harness.center.end(call.id)
        await harness.center.waitUntilIdle()

        #expect(harness.center.call(call.id) == nil)
        #expect(harness.system.records.last == .requestedEnd(call.id))
        #expect(harness.media.commands.last == .stop(call.id, .ended(.hungUp)))
    }

    @Test("The other side declining ends the call, reported to the system")
    func remoteDeclines() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        harness.center.reportEnded(call.id, reason: .remoteDeclined)
        await harness.center.waitUntilIdle()

        #expect(harness.center.calls.isEmpty)
        #expect(harness.system.records.last == .reportedEnded(call.id, .remoteDeclined))
        #expect(harness.media.commands.last == .stop(call.id, .ended(.remoteDeclined)))
    }

    @Test("A call the system won't start ends as failed, with no media, and the refusal is thrown")
    func systemRefusesStart() async throws {
        let harness = Harness()
        harness.system.startError = .systemRefused(code: 6)
        let updates = harness.center.updates()

        await #expect(throws: CallError.systemRefused(code: 6)) {
            try await harness.center.startCall(to: CallHandle("sam"))
        }
        await harness.center.waitUntilIdle()

        let states = await collect(2, from: updates).map(\.state)
        #expect(states == [.outgoingRinging, .ended(.failed)])
        #expect(harness.center.calls.isEmpty)
        #expect(harness.media.commands.isEmpty)
        // The system never had it: it isn't told it ended.
        #expect(harness.system.records.count == 1)
    }

    @Test("Media that can't start ends the call as failed, reported to the system")
    func mediaFails() async throws {
        let harness = Harness()
        harness.media.failsStart = true
        let call = try await harness.center.startCall(to: CallHandle("sam"))
        await harness.center.waitUntilIdle()

        #expect(harness.center.calls.isEmpty)
        #expect(harness.system.records.last == .reportedEnded(call.id, .failed))
        #expect(harness.media.commands == [.start(call.id, isMuted: false), .stop(call.id, .ended(.failed))])
    }

    @Test("Reports for a call that ended, or that doesn't fit its state, change nothing")
    func staleReports() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        harness.center.reportConnected(call.id)
        #expect(harness.state(of: call.id) == .outgoingRinging)

        try harness.center.end(call.id)
        harness.center.reportAnswered(call.id)
        harness.center.reportConnected(call.id)
        harness.center.reportConnectionLost(call.id)
        harness.center.reportEnded(call.id, reason: .remoteHungUp)
        harness.center.reportAnswered(UUID())
        await harness.center.waitUntilIdle()

        #expect(harness.center.calls.isEmpty)
        #expect(harness.system.records == [.requestedStart(call.id), .requestedEnd(call.id)])
    }

    @Test("What the person does to a call that ended throws that it ended; to an unknown one, that it isn't there")
    func actionsOnMissingCalls() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        try harness.center.end(call.id)

        #expect(throws: CallError.callEnded) { try harness.center.end(call.id) }
        #expect(throws: CallError.callEnded) { try harness.center.setMuted(true, for: call.id) }
        #expect(throws: CallError.callNotFound) { try harness.center.answer(UUID()) }
        #expect(throws: CallError.callNotFound) { try harness.center.setHeld(true, for: UUID()) }
    }

    @Test("Answering this device's own call isn't allowed")
    func cannotAnswerOutgoing() async throws {
        let harness = Harness()
        let call = try await harness.startCall()
        #expect(throws: CallError.invalidTransition(from: .outgoingRinging, event: .answered)) {
            try harness.center.answer(call.id)
        }
    }

    @Test("A video or name change shows on the system's screen; a change to nothing new isn't sent")
    func videoAndName() async throws {
        let harness = Harness()
        let call = try await harness.connectedOutgoingCall()
        try harness.center.setVideo(true, for: call.id)
        try harness.center.setVideo(true, for: call.id)
        try harness.center.setDisplayName("Sam and Alex", for: call.id)
        await harness.center.waitUntilIdle()

        let updated = try #require(harness.center.call(call.id))
        #expect(updated.hasVideo)
        #expect(updated.displayName == "Sam and Alex")
        let updates = harness.system.records.filter {
            if case .reportedUpdated = $0 { true } else { false }
        }
        #expect(updates.count == 2)
        #expect(updates.last == .reportedUpdated(updated))
    }
}
