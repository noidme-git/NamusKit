import Foundation
import NamusKitCalls
import NamusKitRTC
import NamusKitTesting
import Testing
@testable import NamusKitCallsRTC

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CallConnectionReporterTests {
    let engine = InMemoryPeerConnectionEngine()

    func makeCenter(media: PeerCallMedia) -> CallCenter {
        CallCenter(system: InAppCallSystem(), media: media, clock: ManualClock())
    }

    @Test("Connected media connects the call; dropped or failed media puts it to reconnecting")
    func reportsEachChange() async throws {
        let media = makeMedia(engine)
        let center = makeCenter(media: media)
        let call = try await center.startCall(to: CallHandle("handle"))
        center.reportAnswered(call.id)
        let reporter = CallConnectionReporter(media: media, center: center)

        reporter.report(.connectionStateChanged(.connected, callID: call.id))
        #expect(center.call(call.id)?.state == .connected)
        reporter.report(.connectionStateChanged(.disconnected, callID: call.id))
        #expect(center.call(call.id)?.state == .reconnecting)
        reporter.report(.connectionStateChanged(.connected, callID: call.id))
        #expect(center.call(call.id)?.state == .connected)
        reporter.report(.connectionStateChanged(.failed, callID: call.id))
        #expect(center.call(call.id)?.state == .reconnecting)
    }

    @Test("New, connecting and closed media, and events that aren't connection changes, change nothing")
    func ignoresTheRest() async throws {
        let media = makeMedia(engine)
        let center = makeCenter(media: media)
        let call = try await center.startCall(to: CallHandle("handle"))
        center.reportAnswered(call.id)
        let reporter = CallConnectionReporter(media: media, center: center)
        for state in [ConnectionState.new, .connecting, .closed] {
            reporter.report(.connectionStateChanged(state, callID: call.id))
        }
        reporter.report(.dataChannelChanged(label: "control", isOpen: false, callID: call.id))
        #expect(center.call(call.id)?.state == .connecting)
    }

    @Test("Running, it connects a call whose media connected with the other side")
    func runsAgainstAWholeCall() async throws {
        let caller = makeMedia(engine)
        let callee = makeMedia(engine)
        let center = makeCenter(media: caller)
        let reporter = CallConnectionReporter(media: caller, center: center)
        let running = Task { await reporter.run() }
        defer { running.cancel() }
        try #require(await eventually { await caller.eventReaders.count == 1 })

        let call = try await center.startCall(to: CallHandle("handle"))
        let offer = try #require(await caller.nextDescription())
        await callee.prepare(Call(id: call.id, direction: .incoming, handle: CallHandle("handle")))
        try await callee.receive(offer, for: call.id)
        let provisional = try #require(await callee.nextDescription())
        try await caller.receive(provisional, for: call.id)
        center.reportAnswered(call.id)
        #expect(await eventually { center.call(call.id)?.state == .connected })
    }

    @Test("A reporter run again after its task was cancelled still reports")
    func runsAgainAfterCancel() async throws {
        let caller = makeMedia(engine)
        let callee = makeMedia(engine)
        let center = makeCenter(media: caller)
        let reporter = CallConnectionReporter(media: caller, center: center)
        let first = Task { await reporter.run() }
        first.cancel()
        await first.value
        try #require(await eventually { await caller.eventReaders.isEmpty })
        let running = Task { await reporter.run() }
        defer { running.cancel() }
        try #require(await eventually { await caller.eventReaders.count == 1 })

        let call = try await center.startCall(to: CallHandle("handle"))
        let offer = try #require(await caller.nextDescription())
        await callee.prepare(Call(id: call.id, direction: .incoming, handle: CallHandle("handle")))
        try await callee.receive(offer, for: call.id)
        let provisional = try #require(await callee.nextDescription())
        try await caller.receive(provisional, for: call.id)
        center.reportAnswered(call.id)
        #expect(await eventually { center.call(call.id)?.state == .connected })
    }
}
