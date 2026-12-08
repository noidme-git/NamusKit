import Foundation
@testable import NamusKitRealtime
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
        await waitUntil { slot.isWaiting }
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
        await waitUntil { slot.isWaiting }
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

@Suite(.timeLimit(.minutes(1)))
struct DeadlineTests {
    @Test func aValueBeforeTheDeadlineIsReturned() async throws {
        let clock = ManualClock()
        let value = try await withDeadline(.seconds(5), on: Timeline(clock)) { () async throws(RealtimeError) in 42 }
        #expect(value == 42)
        #expect(clock.sleeperCount == 0)
    }

    @Test func anOperationStillRunningAtTheDeadlineTimesOut() async throws {
        let clock = ManualClock()
        let slot = CompletionSlot<Int>()
        let timedOut = Counter()
        let racing = Task {
            try await withDeadline(
                .seconds(5),
                on: Timeline(clock),
                onTimeout: { timedOut.increment() },
                operation: { () async throws(RealtimeError) in try await slot.value() }
            )
        }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(5))

        await #expect(throws: RealtimeError.timedOut) {
            _ = try await racing.value
        }
        #expect(timedOut.value == 1)
        #expect(slot.isOpen == false)
    }

    @Test func theOperationsFailureIsThrownAsItIs() async throws {
        let clock = ManualClock()
        await #expect(throws: RealtimeError.connectionFailed(.cannotFindHost)) {
            _ = try await withDeadline(.seconds(5), on: Timeline(clock)) { () async throws(RealtimeError) -> Int in
                throw .connectionFailed(.cannotFindHost)
            }
        }
    }

    @Test func aValueThatComesAfterTheDeadlineIsDiscarded() async throws {
        let clock = ManualClock()
        let discarded = Counter()
        let racing = Task {
            try await withDeadline(
                .seconds(5),
                on: Timeline(clock),
                discard: { _ in discarded.increment() },
                operation: { () async throws(RealtimeError) -> Int in
                    // Gives a value only once it's cancelled, as an operation that can't stop in time might.
                    while Task.isCancelled == false {
                        await Task.yield()
                    }
                    return 1
                }
            )
        }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(5))

        await #expect(throws: RealtimeError.timedOut) {
            _ = try await racing.value
        }
        #expect(discarded.value == 1)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct StateBroadcastTests {
    @Test func aStreamStartsWithTheCurrentState() async {
        let broadcast = StateBroadcast(.connecting)
        var updates = broadcast.makeStream().makeAsyncIterator()
        #expect(await updates.next() == .connecting)
    }

    @Test func everyStreamGetsEachChangeInOrder() async {
        let broadcast = StateBroadcast(.closed(.stopped))
        var first = broadcast.makeStream().makeAsyncIterator()
        var second = broadcast.makeStream().makeAsyncIterator()
        broadcast.publish(.connecting)
        broadcast.publish(.open)

        for expected in [WebSocketConnection.State.closed(.stopped), .connecting, .open] {
            #expect(await first.next() == expected)
            #expect(await second.next() == expected)
        }
        #expect(broadcast.state == .open)
    }

    @Test func publishingTheSameStateAgainChangesNothing() async {
        let broadcast = StateBroadcast(.open)
        var updates = broadcast.makeStream().makeAsyncIterator()
        broadcast.publish(.open)
        broadcast.publish(.waitingForNetwork)

        #expect(await updates.next() == .open)
        #expect(await updates.next() == .waitingForNetwork)
    }

    @Test func finishingEndsEveryStream() async {
        let broadcast = StateBroadcast(.open)
        var before = broadcast.makeStream().makeAsyncIterator()
        broadcast.finish()
        var after = broadcast.makeStream().makeAsyncIterator()

        #expect(await before.next() == .open)
        #expect(await before.next() == nil)
        #expect(await after.next() == .open)
        #expect(await after.next() == nil)
    }

    @Test func aDroppedStreamIsForgotten() async {
        let broadcast = StateBroadcast(.open)
        do {
            var updates = broadcast.makeStream().makeAsyncIterator()
            #expect(await updates.next() == .open)
        }
        broadcast.publish(.connecting)
        #expect(broadcast.state == .connecting)
    }

    @Test func statesDescribeThemselvesWithoutDetails() {
        let closed = RealtimeError.closedByServer(code: 4000, reason: "x")
        #expect(WebSocketConnection.State.waitingToRetry(until: .now, after: closed).description == "waiting to retry")
        #expect(WebSocketConnection.State.closed(.stopped).description == "closed")
    }
}
