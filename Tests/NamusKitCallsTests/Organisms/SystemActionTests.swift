import Foundation
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("The system's actions, hold and mute", .timeLimit(.minutes(1)))
struct SystemActionTests {
    @Test("The system starting this device's call succeeds; starting one it doesn't know, or one that came in, fails")
    func start() async throws {
        let harness = Harness()
        let outgoing = try await harness.startCall()
        #expect(harness.system.perform(.start(outgoing.id)))
        #expect(!harness.system.perform(.start(UUID())))

        try harness.center.end(outgoing.id)
        let incoming = try await harness.ring()
        #expect(!harness.system.perform(.start(incoming.id)))
    }

    @Test("Answering a call the center doesn't know fails")
    func answerUnknown() {
        let harness = Harness()
        #expect(!harness.system.perform(.answer(UUID())))
    }

    @Test("The system holding a call, as for a phone call, holds it and its media without asking the system back")
    func systemHolds() async throws {
        let harness = Harness()
        let call = try await harness.connectedIncomingCall()
        #expect(harness.system.perform(.setHeld(call.id, isOnHold: true)))
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: call.id) == .held)
        #expect(harness.center.activeCall == nil)
        #expect(harness.media.commands.last == .setHeld(call.id, true))
        #expect(!harness.system.records.contains(.requestedHold(call.id, true)))

        #expect(harness.system.perform(.setHeld(call.id, isOnHold: false)))
        await harness.center.waitUntilIdle()
        #expect(harness.state(of: call.id) == .connected)
        #expect(harness.media.commands.last == .setHeld(call.id, false))
    }

    @Test("Holding a call that's held already, or resuming one that isn't, succeeds and changes nothing")
    func holdIdempotent() async throws {
        let harness = Harness()
        let call = try await harness.connectedIncomingCall()
        #expect(harness.system.perform(.setHeld(call.id, isOnHold: false)))
        try harness.center.setHeld(true, for: call.id)
        #expect(harness.system.perform(.setHeld(call.id, isOnHold: true)))
        try harness.center.setHeld(true, for: call.id)
        await harness.center.waitUntilIdle()

        let holds = harness.media.commands.filter { $0 == .setHeld(call.id, true) }
        #expect(holds.count == 1)
        #expect(harness.system.records.filter { $0 == .requestedHold(call.id, true) }.count == 1)
    }

    @Test("A call still ringing can't be held: the system's hold fails, and the app's throws")
    func holdRinging() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        #expect(!harness.system.perform(.setHeld(call.id, isOnHold: true)))
        #expect(throws: CallError.invalidTransition(from: .incomingRinging, event: .held)) {
            try harness.center.setHeld(true, for: call.id)
        }
    }

    @Test("A call held while connecting resumes connected when its media came through on hold")
    func heldWhileConnecting() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        try harness.center.answer(call.id)
        #expect(harness.system.perform(.setHeld(call.id, isOnHold: true)))
        harness.center.reportConnected(call.id)
        await harness.center.waitUntilIdle()

        let held = try #require(harness.center.call(call.id))
        #expect(held.state == .held)
        #expect(held.connectedDate == testStartDate)
        #expect(harness.system.records.contains(.reportedConnected(call.id, testStartDate)))

        #expect(harness.system.perform(.setHeld(call.id, isOnHold: false)))
        #expect(harness.state(of: call.id) == .connected)
    }

    @Test("Muting in the app mutes the media and asks the system; the same again does nothing")
    func muteInApp() async throws {
        let harness = Harness()
        let call = try await harness.connectedOutgoingCall()
        try harness.center.setMuted(true, for: call.id)
        try harness.center.setMuted(true, for: call.id)
        await harness.center.waitUntilIdle()

        #expect(harness.center.call(call.id)?.isMuted == true)
        #expect(harness.media.commands.last == .setMuted(call.id, true))
        #expect(harness.system.records.filter { $0 == .requestedMute(call.id, true) }.count == 1)
    }

    @Test("Muting on the system's screen mutes the media without asking the system back")
    func muteOnSystemScreen() async throws {
        let harness = Harness()
        let call = try await harness.connectedIncomingCall()
        #expect(harness.system.perform(.setMuted(call.id, isMuted: true)))
        await harness.center.waitUntilIdle()

        #expect(harness.center.call(call.id)?.isMuted == true)
        #expect(harness.media.commands.last == .setMuted(call.id, true))
        #expect(!harness.system.records.contains(.requestedMute(call.id, true)))
        #expect(!harness.system.perform(.setMuted(UUID(), isMuted: true)))
    }

    @Test("A call muted while it rings starts its media muted, with no separate mute")
    func mutedBeforeMedia() async throws {
        let harness = Harness()
        let call = try await harness.ring()
        #expect(harness.system.perform(.setMuted(call.id, isMuted: true)))
        try harness.center.answer(call.id)
        await harness.center.waitUntilIdle()

        #expect(harness.media.commands == [.prepare(call.id), .start(call.id, isMuted: true)])
    }

    @Test("The system's audio session turning on and off starts and stops call audio")
    func audio() async throws {
        let harness = Harness()
        #expect(harness.system.perform(.activateAudio))
        #expect(harness.system.perform(.deactivateAudio))
        await harness.center.waitUntilIdle()
        #expect(harness.media.commands == [.startAudio, .stopAudio])
    }

    @Test("A reset of the system's call service ends every call as failed, without telling the system")
    func reset() async throws {
        let harness = Harness(policy: CallCenter.Policy(callWaiting: .holdActiveCall))
        let first = try await harness.connectedOutgoingCall()
        let second = try await harness.ring()
        let recordsBefore = harness.system.records
        let updates = harness.center.updates()

        #expect(harness.system.perform(.reset))
        await harness.center.waitUntilIdle()

        let ended = await collect(2, from: updates)
        #expect(Set(ended.map(\.id)) == [first.id, second.id])
        #expect(ended.allSatisfy { $0.state == .ended(.failed) })
        #expect(harness.center.calls.isEmpty)
        #expect(harness.system.records == recordsBefore)
        // The answered call's media and the ringing call's prepared media both stop, in whatever order.
        let stops = harness.media.commands.suffix(2)
        #expect(stops.contains(.stop(first.id, .ended(.failed))))
        #expect(stops.contains(.stop(second.id, .ended(.failed))))
    }

    @Test("Every change to a call comes through the updates, in order")
    func updatesInOrder() async throws {
        let harness = Harness()
        let updates = harness.center.updates()
        let call = try await harness.connectedIncomingCall()
        try harness.center.setMuted(true, for: call.id)
        try harness.center.end(call.id)

        let changes = await collect(5, from: updates)
        #expect(changes.map(\.state) == [.incomingRinging, .connecting, .connected, .connected, .ended(.hungUp)])
        #expect(changes[3].isMuted)
    }
}
