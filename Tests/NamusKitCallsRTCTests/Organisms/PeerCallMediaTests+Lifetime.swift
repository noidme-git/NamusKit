import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitCalls
@testable import NamusKitCallsRTC
@testable import NamusKitRTC

// A call's media from first to last: the center prepares, starts and stops it, and a dropped call recovers.
extension PeerCallMediaTests {
    /// Ways a call ringing here ends without being answered.
    enum UnansweredEnd: CaseIterable {
        case declined
        case cancelledByCaller
        case unanswered
    }

    // MARK: The center owns each call's media

    @Test(
        "A contact's call that rings and ends unanswered closes its session and connection",
        arguments: UnansweredEnd.allCases
    )
    @MainActor
    func unansweredRingingCallCloses(_ end: UnansweredEnd) async throws {
        let clock = ManualClock()
        let media = makeMedia(engine)
        let center = CallCenter(system: InAppCallSystem(), media: media, clock: clock)
        let callID = UUID()
        _ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: CallHandle("handle")))
        #expect(await media.session(for: callID) != nil)
        let connection = try #require(engine.connections.first)

        switch end {
        case .declined: try center.end(callID)
        case .cancelledByCaller: center.reportEnded(callID, reason: .remoteHungUp)
        case .unanswered: clock.advance(by: center.policy.incomingRingTimeout)
        }
        #expect(await eventually { center.call(callID) == nil })
        await center.waitUntilIdle()
        #expect(await media.session(for: callID) == nil)
        #expect(connection.isClosed)
    }

    @Test("A call turned away as busy never gets a session")
    @MainActor
    func busyCallGetsNoSession() async throws {
        let media = makeMedia(engine)
        let center = CallCenter(system: InAppCallSystem(), media: media, clock: ManualClock())
        _ = try await center.startCall(to: CallHandle("handle"))
        await center.waitUntilIdle()
        let callID = UUID()

        await #expect(throws: CallError.busy) {
            try await center.reportIncomingCall(IncomingCall(id: callID, handle: CallHandle("other")))
        }
        await center.waitUntilIdle()
        #expect(await media.session(for: callID) == nil)
        await #expect(throws: RTCError.sessionNotFound) { try await media.receive(voiceOffer, for: callID) }
        #expect(engine.connections.count == 1)
    }

    @Test("A call the center reports has its session ready for the offer that came with it")
    @MainActor
    func reportedCallTakesItsOffer() async throws {
        let caller = makeMedia(engine)
        let callee = makeMedia(engine)
        let center = CallCenter(system: InAppCallSystem(), media: callee, clock: ManualClock())
        let callID = UUID()
        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())

        _ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: CallHandle("handle")))
        try await callee.receive(offer, for: callID)
        #expect(await callee.nextDescription()?.kind == .provisionalAnswer)
    }

    // MARK: Recovery by itself

    @Test("A caller's call whose connection drops recovers by itself, again after the policy's wait, until it's back")
    func recoversDroppedConnection() async throws {
        let clock = ManualClock()
        let media = PeerCallMedia(engine: engine, policy: ICEPolicy(bundlesCandidates: false), clock: clock)
        let callID = UUID()
        try await media.start(call(callID, .outgoing))
        let connection = try #require(engine.connections.first)

        connection.emit(.connectionStateChanged(.connected))
        connection.emit(.connectionStateChanged(.disconnected))
        try #require(await eventually { connection.offers == [false, true] })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: RecoveryPolicy.standard.retryDelay(afterAttempt: 1))
        #expect(await eventually { connection.offers == [false, true, true] })

        connection.emit(.connectionStateChanged(.connected))
        #expect(await eventually { await media.recoveries.isEmpty })
    }

    @Test("A callee's call whose connection drops waits for the caller's offer")
    func calleeLeavesRecoveryToTheCaller() async throws {
        let clock = ManualClock()
        let callID = UUID()
        let media = PeerCallMedia(engine: engine, trust: { _ in .contact }, clock: clock)
        await media.prepare(call(callID, .incoming))
        let connection = try #require(engine.connections.first)
        let events = await media.events()

        connection.emit(.connectionStateChanged(.connected))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: events) { $0 == .connectionStateChanged(.disconnected, callID: callID) }
        #expect(await media.recoveries.isEmpty)
        #expect(connection.offers.isEmpty)
    }
}
