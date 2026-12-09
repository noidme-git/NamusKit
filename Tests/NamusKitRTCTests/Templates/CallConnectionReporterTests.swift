import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitRTC

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CallConnectionReporterTests {
    let engine = InMemoryPeerConnectionEngine()

    func makeCenter(media: PeerCallMedia) -> CallCenter {
        CallCenter(system: InAppCallSystem(), media: media, clock: ManualClock())
    }

    @Test("Connected media connects the call; dropped or failed media puts it to reconnecting")
    func reportsEachChange() async throws {
        let media = PeerCallMedia(engine: engine, clock: ImmediateClock())
        let center = makeCenter(media: media)
        let call = try await center.startCall(to: CallHandle("handle"))
        center.reportAnswered(call.id)
        let reporter = CallConnectionReporter(media: media, center: center)

        reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: .connected))
        #expect(center.call(call.id)?.state == .connected)
        reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: .disconnected))
        #expect(center.call(call.id)?.state == .reconnecting)
        reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: .connected))
        #expect(center.call(call.id)?.state == .connected)
        reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: .failed))
        #expect(center.call(call.id)?.state == .reconnecting)
    }

    @Test("New, connecting and closed media change nothing")
    func ignoresTheRest() async throws {
        let media = PeerCallMedia(engine: engine, clock: ImmediateClock())
        let center = makeCenter(media: media)
        let call = try await center.startCall(to: CallHandle("handle"))
        center.reportAnswered(call.id)
        let reporter = CallConnectionReporter(media: media, center: center)
        for state in [ConnectionState.new, .connecting, .closed] {
            reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: state))
        }
        #expect(center.call(call.id)?.state == .connecting)
    }

    @Test("Running, it connects a call whose media connected with the other side")
    func runsAgainstAWholeCall() async throws {
        let caller = PeerCallMedia(engine: engine, clock: ImmediateClock())
        let callee = PeerCallMedia(engine: engine, clock: ImmediateClock())
        let center = makeCenter(media: caller)
        let reporter = CallConnectionReporter(media: caller, center: center)
        let running = Task { await reporter.run() }
        defer { running.cancel() }

        var callerSignals = caller.signals.makeAsyncIterator()
        var calleeSignals = callee.signals.makeAsyncIterator()
        let call = try await center.startCall(to: CallHandle("handle"))
        guard case .description(let offer, _)? = await callerSignals.next() else {
            Issue.record("No offer")
            return
        }
        await callee.ring(call.id, from: .contact, hasVideo: false)
        try await callee.receive(offer, for: call.id)
        guard case .description(let provisional, _)? = await calleeSignals.next() else {
            Issue.record("No provisional answer")
            return
        }
        try await caller.receive(provisional, for: call.id)
        center.reportAnswered(call.id)
        #expect(await eventually { center.call(call.id)?.state == .connected })
    }
}
