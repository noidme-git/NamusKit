import Foundation
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct WriteFailureTests {
    @Test func aFailedWriteGoesFirstOnTheNextSocket() async throws {
        let harness = Harness()
        let first = try await harness.open()
        first.setHoldsSends(true)
        let failing = Task { try await harness.connection.send(.text("failed once")) }
        #expect(try await first.nextHeldSend() == .text("failed once"))
        let behind = Task { try await harness.connection.send(.text("behind it")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        first.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        try await failing.value
        try await behind.value
        #expect(first.sentMessages.isEmpty)
        #expect(second.sentMessages == [.text("failed once"), .text("behind it")])
    }

    @Test func stoppingDuringAWriteFailsItWithStopped() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        socket.setHoldsSends(true)
        let sending = Task { try await harness.connection.send(.text("in flight")) }
        _ = try await socket.nextHeldSend()

        await harness.connection.stop()
        await #expect(throws: RealtimeError.stopped) {
            try await sending.value
        }
    }

    @Test func cancellingDuringAWriteFailsItAndItIsNotWrittenAgain() async throws {
        let harness = Harness()
        let first = try await harness.open()
        first.setHoldsSends(true)
        let sending = Task { try await harness.connection.send(.text("never mind")) }
        _ = try await first.nextHeldSend()

        sending.cancel()
        #expect(await eventually { await harness.connection.write?.failsWith == .cancelled })
        first.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        await #expect(throws: RealtimeError.cancelled) {
            try await sending.value
        }
        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        try await harness.connection.send(.text("next"))
        #expect(second.sentMessages == [.text("next")])
    }

    @Test func aMessageWhoseWritesKeepFailingFailsAndTheQueueGoesOn() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.maximumWriteAttempts = 2
        let harness = Harness(configuration: configuration)
        let tooLarge = RealtimeError.closedByServer(code: 1009, reason: nil)
        let first = try await harness.open()
        first.setHoldsSends(true)
        let doomed = Task { try await harness.connection.send(.text("too large")) }
        _ = try await first.nextHeldSend()
        let behind = Task { try await harness.connection.send(.text("behind it")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        first.failHeldSend(with: tooLarge)
        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: harness.clock.pendingWaits[0])
        let second = try await harness.server.nextSocket()
        second.setHoldsSends(true)
        second.accept()
        #expect(try await second.nextHeldSend() == .text("too large"))
        second.failHeldSend(with: tooLarge)
        await #expect(throws: tooLarge) {
            try await doomed.value
        }

        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: harness.clock.pendingWaits[0])
        let third = try await harness.server.nextSocket()
        third.accept()
        try await behind.value
        #expect(third.sentMessages == [.text("behind it")])
    }
}
