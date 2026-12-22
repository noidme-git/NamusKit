import Foundation
import NamusKitCore
import NamusKitNotifications
import Testing
@testable import NamusKitCalls

/// A push payload as these tests write it: the call's identifier and caller, as JSON, or a cancel for the call.
private struct CallPayload: Codable {
    var id: UUID
    var caller = "caller"
    var video = false
    var isCancel = false
}

private struct NotACall: Error {}

/// Reads a ``CallPayload``, as an app's decoder would.
private let decodeCallPayload: @Sendable (Data) throws -> VoIPPush = { data in
    guard let push = try? JSONDecoder().decode(CallPayload.self, from: data) else { throw NotACall() }
    if push.isCancel {
        return .end(push.id, reason: .remoteHungUp)
    }
    let handle = CallHandle(push.caller)
    return .ring(IncomingCall(id: push.id, handle: handle, displayName: push.caller, hasVideo: push.video))
}

private func payload(_ id: UUID, caller: String = "caller", video: Bool = false) throws -> Data {
    try JSONEncoder().encode(CallPayload(id: id, caller: caller, video: video))
}

private func cancelPayload(_ id: UUID) throws -> Data {
    try JSONEncoder().encode(CallPayload(id: id, isCancel: true))
}

/// Counts the completions a push handed back.
@MainActor
final class Completions {
    var count = 0
    func next() -> @MainActor () -> Void {
        { self.count += 1 }
    }
}

@MainActor
@Suite("VoIP pushes", .timeLimit(.minutes(1)))
struct VoIPPushTests {
    let harness: Harness
    let source = FakeVoIPPushSource()
    let receiver: VoIPPushReceiver
    let completions = Completions()

    init() {
        harness = Harness(policy: CallCenter.Policy(callWaiting: .off))
        receiver = VoIPPushReceiver(
            center: harness.center,
            source: source,
            registration: PushRegistration(store: InMemoryKeyValueStore()) { _ in },
            decodePush: decodeCallPayload
        )
        receiver.start()
    }

    @Test("Starting starts the source, with the receiver; stopping stops it")
    func startsSource() {
        #expect(source.receiver === receiver)
        #expect(source.isStarted)
        receiver.stop()
        #expect(!source.isStarted)
    }

    @Test("A ring push reports the call to the system before it returns, and the call rings")
    func ringReportsAtOnce() async throws {
        harness.system.holdsReportCompletions = true
        let id = UUID()
        receiver.didReceivePush(try payload(id, caller: "sam", video: true), completion: completions.next())

        // Reported synchronously, before the system has even answered.
        #expect(harness.system.records == [.reportedIncoming(id)])
        let call = try #require(harness.center.call(id))
        #expect(call.state == .incomingRinging)
        #expect(call.displayName == "sam")
        #expect(call.hasVideo)
        #expect(completions.count == 0, "the push is done once the system has the call")

        harness.system.finishReports()
        #expect(completions.count == 1)
    }

    @Test("A cancel push reports the ringing call again, then ends it for the push's reason")
    func cancelEndsRingingCall() async throws {
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())
        let updates = harness.center.updates()
        receiver.didReceivePush(try cancelPayload(id), completion: completions.next())
        await harness.center.waitUntilIdle()

        #expect(
            harness.system.records == [.reportedIncoming(id), .reportedIncoming(id), .reportedEnded(id, .remoteHungUp)]
        )
        #expect(await collect(1, from: updates).first?.state == .ended(.remoteHungUp))
        #expect(harness.center.calls.isEmpty)
        #expect(completions.count == 2)
        #expect(harness.media.commands == [.prepare(id), .stop(id, .ended(.remoteHungUp))])
    }

    @Test("A cancel push for a call that isn't here is reported as a call that ends at once")
    func cancelForUnknownCall() throws {
        receiver.didReceivePush(try cancelPayload(UUID()), completion: completions.next())

        #expect(harness.system.records == [.reportedDiscarded])
        #expect(completions.count == 1)
    }

    @Test("A push the decoder can't read is reported as a call that ends at once, and nothing rings")
    func badPayloadReportsDiscarded() {
        receiver.didReceivePush(Data("not json".utf8), completion: completions.next())

        #expect(harness.system.records == [.reportedDiscarded])
        #expect(harness.center.calls.isEmpty)
        #expect(completions.count == 1)
    }

    @Test("An empty payload, as a push that isn't JSON arrives, is reported as a call that ends at once")
    func emptyPayload() {
        receiver.didReceivePush(Data(), completion: completions.next())
        #expect(harness.system.records == [.reportedDiscarded])
        #expect(completions.count == 1)
    }

    @Test("A copy of the push for a call that rings is reported again and changes nothing")
    func duplicatePush() async throws {
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())
        receiver.didReceivePush(try payload(id), completion: completions.next())

        #expect(harness.system.records == [.reportedIncoming(id), .reportedIncoming(id)])
        #expect(harness.center.calls.count == 1)
        #expect(completions.count == 2)
    }

    @Test("A push for a call its signal rang first is reported again under the same identifier, and changes nothing")
    func pushAfterSignal() async throws {
        let incoming = Harness.incoming()
        _ = try await harness.ring(incoming)
        receiver.didReceivePush(try payload(incoming.id), completion: completions.next())

        #expect(harness.system.records == [.reportedIncoming(incoming.id), .reportedIncoming(incoming.id)])
        #expect(harness.center.calls.count == 1)
    }

    @Test("A late push for a call that ended is reported as a call that ends at once, and doesn't ring again")
    func pushAfterEnd() async throws {
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())
        try harness.center.end(id)
        await harness.center.waitUntilIdle()
        receiver.didReceivePush(try payload(id), completion: completions.next())

        #expect(harness.system.records.last == .reportedDiscarded)
        #expect(harness.center.calls.isEmpty)
        #expect(completions.count == 2)
    }

    @Test("A push during another call is reported, then ended as busy once the system has it, and the app hears")
    func pushWhileBusy() async throws {
        let first = try await harness.connectedOutgoingCall()
        harness.system.holdsReportCompletions = true
        let updates = harness.center.updates()
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())

        #expect(harness.system.records.last == .reportedIncoming(id))
        #expect(harness.center.calls.map(\.id) == [first.id])
        let turnedAway = await collect(1, from: updates).first
        #expect(turnedAway?.id == id)
        #expect(turnedAway?.state == .ended(.busy))

        // The end waits until the system has the call.
        harness.system.finishReports()
        await harness.center.waitUntilIdle()
        #expect(
            harness.system.records.suffix(3) == [.reportedIncoming(id), .reportCompleted(id), .reportedEnded(id, .busy)]
        )
        #expect(completions.count == 1)
        #expect(!harness.media.commands.contains(.prepare(id)), "a call turned away never reaches the media")
    }

    @Test("A call a push brought while busy is turned away as busy again when its signal comes")
    func signalAfterBusyPush() async throws {
        _ = try await harness.connectedOutgoingCall()
        let incoming = Harness.incoming()
        receiver.didReceivePush(try payload(incoming.id), completion: completions.next())
        await harness.center.waitUntilIdle()

        await #expect(throws: CallError.busy) { try await harness.center.reportIncomingCall(incoming) }
    }

    @Test("A pushed call the system won't ring ends as silenced, and the push is done")
    func pushSilenced() async throws {
        harness.system.incomingResult = .failure(.filteredByFocus)
        let updates = harness.center.updates()
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())

        #expect(await collect(2, from: updates).map(\.state) == [.incomingRinging, .ended(.silenced)])
        #expect(harness.center.calls.isEmpty)
        #expect(completions.count == 1)
    }

    @Test("Answering a pushed call before the system has finished reporting it waits for the report")
    func answerWaitsForReport() async throws {
        harness.system.holdsReportCompletions = true
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())
        let updates = harness.center.updates()
        try harness.center.answer(id)
        #expect(await collect(1, from: updates).first?.state == .connecting)

        harness.system.finishReports()
        await harness.center.waitUntilIdle()
        #expect(harness.system.records == [.reportedIncoming(id), .reportCompleted(id), .requestedAnswer(id)])
    }

    @Test("A pushed call that nobody answers ends after the ring time")
    func pushedRingTimesOut() async throws {
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())
        let ended = await harness.advance(by: CallCenter.Policy.standard.incomingRingTimeout, untilEnded: id)
        #expect(ended?.state == .ended(.unanswered))
    }
}
