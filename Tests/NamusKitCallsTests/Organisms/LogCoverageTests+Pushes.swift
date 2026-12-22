import Foundation
import NamusKitCore
import NamusKitNotifications
import Testing
@testable import NamusKitCalls

/// What a test's push asks for, as JSON: ring a call, or end it.
private struct PushPayload: Codable {
    var id: UUID
    var isEnd = false
}

/// What a decoder throws for a payload that isn't a call.
private struct NotACall: Error {}

/// Reads a ``PushPayload``, as an app's decoder would.
private let decodePush: @Sendable (Data) throws -> VoIPPush = { data in
    guard let push = try? JSONDecoder().decode(PushPayload.self, from: data) else { throw NotACall() }
    if push.isEnd {
        return .end(push.id, reason: .remoteHungUp)
    }
    return .ring(IncomingCall(id: push.id, handle: CallHandle("zebra-handle"), displayName: "Zebra Caller"))
}

extension LogCoverageTests {
    @Test func aReceiverLogsEachPushAndTokenAndTheCenterWhatItDoesWithThem() async throws {
        let center = makeCenter()
        let receiver = VoIPPushReceiver(
            center: center,
            source: FakeVoIPPushSource(),
            registration: PushRegistration(store: InMemoryKeyValueStore()) { _ in },
            decodePush: decodePush,
            log: log
        )
        let id = UUID()
        let ring = try JSONEncoder().encode(PushPayload(id: id))
        let end = try JSONEncoder().encode(PushPayload(id: id, isEnd: true))

        receiver.start()
        await deliver(ring, to: receiver)
        await deliver(ring, to: receiver)
        await deliver(end, to: receiver)
        await deliver(end, to: receiver)
        await deliver(ring, to: receiver)
        await deliver(Data("zebra".utf8), to: receiver)
        let active = try await center.startCall(to: handle)
        let other = UUID()
        await deliver(try JSONEncoder().encode(PushPayload(id: other)), to: receiver)
        receiver.pushTokenDidChange(Data(repeating: 0xAB, count: 32))
        receiver.pushTokenDidChange(nil)
        receiver.stop()
        await receiver.waitForTokenUpdates()
        await center.waitUntilIdle()

        let call = token(id)
        let pushes = "calls.voip-push"
        expectEntry(.info, pushes, "Started VoIP pushes")
        expectEntry(.debug, pushes, "A VoIP push arrived: \(ring.count) bytes")
        expectEntry(.info, pushes, "A VoIP push rings call \(call)")
        expectEntry(.info, pushes, "A VoIP push ends call \(call): remoteHungUp")
        expectEntry(.warning, pushes, "A VoIP push asked for nothing, reported and ended")
        expectEntry(.debug, pushes, "A VoIP push token arrived: handing it to the registration")
        expectEntry(.notice, pushes, "The VoIP push token stopped working")
        expectEntry(.info, pushes, "Stopped VoIP pushes")
        let calls = "calls"
        expectEntry(.info, calls, "Call \(call) came in by push, video false")
        expectEntry(.debug, calls, "A push for call \(call), which is here already: reported again")
        expectEntry(.debug, calls, "A push ends call \(call): reported again, then ended")
        expectEntry(.info, calls, "Call \(call) ended elsewhere: remoteHungUp")
        expectEntry(.notice, calls, "A push ends call \(call), which isn't here: reported and ended")
        expectEntry(.notice, calls, "A push for call \(call), which ended: reported and ended")
        expectEntry(.notice, calls, "Call \(token(other)) turned away: busy in another")
        expectEntry(.debug, calls, "Telling the system call \(token(other)) ended as busy")
        #expect(center.call(active.id) != nil)
        expectNothingPersonal()
    }

    /// Hands `payload` to the receiver as a push, and waits until the system has the call it reports.
    func deliver(_ payload: Data, to receiver: VoIPPushReceiver) async {
        await withCheckedContinuation { continuation in
            receiver.didReceivePush(payload) { continuation.resume() }
        }
    }
}

extension LogCoverageTests {
    @Test("The PushKit source writes what it asks and hears, a payload that isn't JSON at warning, and no receiver at error")
    func thePushKitSourceLogsWhatItAsksAndHears() async {
        let registry = FakePushRegistry()
        let source = PushKitSource(log: log) { _ in registry }
        let receiver = VoIPPushReceiver(
            center: makeCenter(),
            source: source,
            registration: PushRegistration(store: InMemoryKeyValueStore()) { _ in },
            decodePush: decodePush
        )
        source.stop()
        source.pushDidArrive(Data("{}".utf8)) {}
        registry.pushToken = Data(repeating: 0xAB, count: 32)
        receiver.start()
        source.tokenDidChange(Data(repeating: 0xCD, count: 32))
        source.pushDidArrive(nil) {}
        receiver.stop()
        source.tokenDidInvalidate()
        await receiver.waitForTokenUpdates()

        let pushKit = "calls.pushkit"
        expectEntry(.debug, pushKit, "VoIP pushes never started: the stop does nothing")
        expectEntry(.error, pushKit, "A VoIP push arrived with no receiver: no call reported")
        expectEntry(.info, pushKit, "Asked PushKit for VoIP pushes, with a token already: true")
        expectEntry(.debug, pushKit, "PushKit gave the VoIP push token")
        expectEntry(.warning, pushKit, "A VoIP push's payload isn't JSON: handed on empty")
        expectEntry(.info, pushKit, "Stopped asking PushKit for VoIP pushes, with a token to invalidate: true")
        expectEntry(.notice, pushKit, "PushKit invalidated the VoIP push token")
        expectEntry(.debug, pushKit, "Let the receiver go, as pushes were stopped")
        expectNothingPersonal()
    }
}
