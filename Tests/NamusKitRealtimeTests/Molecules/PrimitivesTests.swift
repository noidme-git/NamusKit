import Foundation
import NamusKitCore
@testable import NamusKitRealtime
import NamusKitCoreTesting
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1)))
struct CompletionSlotTests {
    @Test func aResultGivenBeforeTheWaitIsReturnedAtOnce() async throws {
        let slot = CompletionSlot<Int>()
        #expect(slot.resolve(.success(7)))
        #expect(try await slot.value() == 7)
    }

    @Test func aResultGivenDuringTheWaitEndsIt() async throws {
        let slot = CompletionSlot<Int>()
        let waiting = Task { try await slot.value() }
        #expect(await eventually { slot.isWaiting })
        slot.resolve(.success(8))
        #expect(try await waiting.value == 8)
    }

    @Test func onlyTheFirstResultCounts() async throws {
        let slot = CompletionSlot<Int>()
        #expect(slot.resolve(.failure(.timedOut)))
        #expect(slot.resolve(.success(9)) == false)
        await #expect(throws: RealtimeError.timedOut) {
            _ = try await slot.value()
        }
    }

    @Test func cancellingTheWaitEndsItAndTurnsLaterResultsAway() async throws {
        let slot = CompletionSlot<Int>()
        let waiting = Task { try await slot.value() }
        #expect(await eventually { slot.isWaiting })
        waiting.cancel()
        await #expect(throws: RealtimeError.cancelled) {
            _ = try await waiting.value
        }
        #expect(slot.resolve(.success(10)) == false)
        #expect(slot.isOpen == false)
    }

    @Test func aWaitStartedAfterCancellationEndsAtOnce() async throws {
        let slot = CompletionSlot<Int>()
        let waiting = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await slot.value()
        }
        await #expect(throws: RealtimeError.cancelled) {
            _ = try await waiting.value
        }
    }
}

struct ConnectionStateTests {
    @Test func statesDescribeThemselvesWithoutDetails() {
        let closed = RealtimeError.closedByServer(code: 4000, reason: "x")
        #expect(WebSocketConnection.State.waitingToRetry(until: .now, after: closed).description == "waiting to retry")
        #expect(WebSocketConnection.State.closed(.stopped).description == "closed")
    }
}

struct RealtimeErrorTests {
    @Test func anErrorDescribesItselfByItsCodesWithoutTheServersReason() {
        let closed = RealtimeError.closedByServer(code: 4001, reason: "account 1234 revoked")
        #expect(closed.description == "closed by server (code 4001)")
        #expect(String(reflecting: closed) == "closed by server (code 4001)")
        #expect(RealtimeError.handshakeRejected(statusCode: 503, retryAfter: .seconds(9)).description
            == "handshake rejected (status 503)")
        #expect(RealtimeError.connectionFailed(.timedOut).description == "connection failed (URLError -1001)")
    }
}

@Suite(.timeLimit(.minutes(1)))
struct InboxTests {
    @Test func eachMessageGoesToOneReaderInOrder() async {
        let inbox = Inbox(capacity: 10)
        inbox.add(.text("1"))
        inbox.add(.text("2"))
        #expect(await inbox.next() == .text("1"))
        #expect(await inbox.next() == .text("2"))
        #expect(inbox.unreadCount == 0)
    }

    @Test func aReaderCancelledWhileWaitingLeavesTheNextMessageForTheNextReader() async {
        let inbox = Inbox(capacity: 10)
        let waiting = Task { await inbox.next() }
        #expect(await eventually { inbox.waitingReaderCount == 1 })
        waiting.cancel()
        #expect(await waiting.value == nil)

        inbox.add(.text("kept"))
        #expect(await inbox.next() == .text("kept"))
    }

    @Test func aFullInboxHoldsTheReceiveBackUntilAReaderTakesAMessage() async throws {
        let inbox = Inbox(capacity: 1)
        inbox.add(.text("1"))
        let receiving = Task { try await inbox.waitForRoom() }
        #expect(await eventually { inbox.isHoldingBackReceives })

        #expect(await inbox.next() == .text("1"))
        try await receiving.value
        #expect(inbox.isHoldingBackReceives == false)
    }

    @Test func finishingHandsOutWhatIsUnreadThenEnds() async throws {
        let inbox = Inbox(capacity: 1)
        inbox.add(.text("last"))
        let receiving = Task { try await inbox.waitForRoom() }
        #expect(await eventually { inbox.isHoldingBackReceives })
        inbox.finish()

        try await receiving.value
        inbox.add(.text("too late"))
        #expect(await inbox.next() == .text("last"))
        #expect(await inbox.next() == nil)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ReceiveBufferTests {
    /// A source whose receives the test completes, one at a time, as `URLSessionWebSocketTask` does.
    private final class ScriptedSource: Sendable {
        private let pending = Mutex<[ReceiveBuffer.Completion]>([])

        var receiveCount: Int {
            pending.withLock { $0.count }
        }

        func receive(_ completion: @escaping ReceiveBuffer.Completion) {
            pending.withLock { $0.append(completion) }
        }

        func complete(with result: Result<SocketMessage, RealtimeError>) {
            let completion = pending.withLock { $0.removeFirst() }
            completion(result)
        }
    }

    @Test func aMessageThatComesForACancelledReceiveGoesToTheNextOne() async throws {
        let source = ScriptedSource()
        let buffer = ReceiveBuffer { source.receive($0) }
        let cancelled = Task { try await buffer.receive() }
        #expect(await eventually { source.receiveCount == 1 })
        cancelled.cancel()
        await #expect(throws: RealtimeError.cancelled) {
            _ = try await cancelled.value
        }

        source.complete(with: .success(.text("kept")))
        #expect(try await buffer.receive() == .text("kept"))
        #expect(source.receiveCount == 0)
    }

    @Test func waitingReceivesGetTheSourcesResultsInOrder() async throws {
        let source = ScriptedSource()
        let buffer = ReceiveBuffer { source.receive($0) }
        let first = Task { try await buffer.receive() }
        #expect(await eventually { source.receiveCount == 1 })
        let second = Task { try await buffer.receive() }
        source.complete(with: .success(.text("1")))
        #expect(await eventually { source.receiveCount == 1 })
        source.complete(with: .failure(.closedByServer(code: 1000, reason: nil)))

        #expect(try await first.value == .text("1"))
        await #expect(throws: RealtimeError.closedByServer(code: 1000, reason: nil)) {
            _ = try await second.value
        }
    }
}
