import Foundation
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("Media that connects while a call rings", .timeLimit(.minutes(1)))
struct EarlyMediaTests {
    let harness = Harness()

    @Test("A call that came in, connected while ringing, is connected as it's answered, with no connect time limit")
    func incomingConnectedBeforeAnswer() async throws {
        let call = try await harness.ring()
        harness.center.reportConnected(call.id)
        await harness.center.waitUntilIdle()
        #expect(harness.state(of: call.id) == .incomingRinging)
        #expect(harness.center.call(call.id)?.connectedDate == nil)
        #expect(!harness.system.records.contains { if case .reportedConnected = $0 { true } else { false } })

        harness.clock.advance(by: .seconds(2))
        try harness.center.answer(call.id)
        await harness.center.waitUntilIdle()

        let answered = try #require(harness.center.call(call.id))
        #expect(answered.state == .connected)
        #expect(answered.connectedDate == harness.date(after: .seconds(2)))
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
        #expect(harness.system.records.contains(.reportedConnected(call.id, harness.date(after: .seconds(2)))))
    }

    @Test("A call answered on the system's screen after its media came through is connected too")
    func systemAnswerAfterEarlyMedia() async throws {
        let call = try await harness.ring()
        harness.center.reportConnected(call.id)
        #expect(harness.system.perform(.answer(call.id)))
        await harness.center.waitUntilIdle()

        #expect(harness.state(of: call.id) == .connected)
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
    }

    @Test("This device's call, connected while ringing, is connected as the other side answers, after connecting")
    func outgoingConnectedBeforeAnswer() async throws {
        let call = try await harness.startCall()
        harness.center.reportConnected(call.id)
        harness.center.reportAnswered(call.id)
        await harness.center.waitUntilIdle()

        let answered = try #require(harness.center.call(call.id))
        #expect(answered.state == .connected)
        #expect(harness.center.timeoutDeadline(for: call.id) == nil)
        let systemSteps = harness.system.records.filter {
            switch $0 {
            case .reportedConnecting, .reportedConnected: true
            default: false
            }
        }
        #expect(systemSteps == [.reportedConnecting(call.id), .reportedConnected(call.id, testStartDate)])
    }

    @Test("A ringing call whose early media dropped again connects as usual once answered")
    func earlyMediaLost() async throws {
        let call = try await harness.ring()
        harness.center.reportConnected(call.id)
        harness.center.reportConnectionLost(call.id)
        try harness.center.answer(call.id)

        #expect(harness.state(of: call.id) == .connecting)
        #expect(harness.center.timeoutDeadline(for: call.id) != nil)
    }

    @Test("A ringing call still times out when its media came through but nobody answered")
    func earlyMediaStillRingsOut() async throws {
        let call = try await harness.ring()
        harness.center.reportConnected(call.id)
        let ended = await harness.advance(by: CallCenter.Policy.standard.incomingRingTimeout, untilEnded: call.id)
        #expect(ended?.state == .ended(.unanswered))
    }

    @Test("A report reaches the system while a request it hasn't finished is still out")
    func reportsDoNotWaitForRequests() async throws {
        harness.system.holdsRequestCompletions = true
        let call = try await harness.ring()
        try harness.center.answer(call.id)
        harness.center.reportConnected(call.id)
        await harness.center.waitUntilIdle()

        let connected = harness.system.records.contains {
            if case .reportedConnected(call.id, _) = $0 { true } else { false }
        }
        #expect(connected, "the connection lets the system's held Accept go, so it can't wait for the answer request")
        harness.system.finishRequests()
    }
}
