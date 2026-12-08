import Foundation
import Testing
@testable import NamusKitCalls

/// A push payload as these tests write it: the call's identifier and caller, as JSON.
private struct RingPayload: Codable {
    var id: UUID
    var caller: String
    var video = false
}

private struct NotACall: Error {}

/// Reads a ``RingPayload``, as an app's decoder would.
private let decodeRing: @Sendable (Data) throws -> IncomingCall = { data in
    guard let ring = try? JSONDecoder().decode(RingPayload.self, from: data) else { throw NotACall() }
    return IncomingCall(id: ring.id, handle: CallHandle(ring.caller), displayName: ring.caller, hasVideo: ring.video)
}

private func payload(_ id: UUID, caller: String = "caller", video: Bool = false) throws -> Data {
    try JSONEncoder().encode(RingPayload(id: id, caller: caller, video: video))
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
    let registry = FakeVoIPPushRegistry()
    let receiver: VoIPPushReceiver
    let completions = Completions()

    init() {
        harness = Harness(policy: CallCenter.Policy(callWaiting: .off))
        receiver = VoIPPushReceiver(
            center: harness.center,
            registry: registry,
            uploader: FakeTokenUploader(),
            decodeCall: decodeRing
        )
        receiver.start()
    }

    @Test("Starting registers with the registry; stopping unregisters")
    func registers() {
        #expect(registry.receiver === receiver)
        #expect(registry.isRegistered)
        receiver.stop()
        #expect(!registry.isRegistered)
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

    @Test("A push for a call whose signal rang it first is reported under its own identifier and changes nothing")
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
        await Task.yield()
        #expect(!harness.system.records.contains(.reportedEnded(id, .busy)))
        harness.system.finishReports()
        await harness.center.waitUntilIdle()
        #expect(harness.system.records.last == .reportedEnded(id, .busy))
        #expect(completions.count == 1)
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
        try harness.center.answer(id)
        await Task.yield()
        #expect(!harness.system.records.contains(.requestedAnswer(id)))

        harness.system.finishReports()
        await harness.center.waitUntilIdle()
        #expect(harness.system.records == [.reportedIncoming(id), .requestedAnswer(id)])
    }

    @Test("A pushed call that nobody answers ends after the ring time")
    func pushedRingTimesOut() async throws {
        let id = UUID()
        receiver.didReceivePush(try payload(id), completion: completions.next())
        let ended = await harness.advance(by: CallCenter.Policy.standard.incomingRingTimeout, untilEnded: id)
        #expect(ended?.state == .ended(.unanswered))
    }
}
