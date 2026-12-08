import Testing
@testable import NamusKitAPI

@Suite(.timeLimit(.minutes(1)))
struct WriteBudgetTests {
    // MARK: Burst and refill

    @Test func theBurstGoesAtOnce() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 3, perSecond: 1, clock: clock)
        for _ in 0..<3 {
            try await budget.acquire()
        }
        #expect(clock.sleeps.isEmpty)
    }

    @Test func afterTheBurstEachWriteWaitsForItsRefill() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 2, perSecond: 4, clock: clock)
        for _ in 0..<4 {
            try await budget.acquire()
        }
        #expect(clock.sleeps.map(milliseconds) == [250, 250])
    }

    @Test func aRefillNeverGoesAboveTheBurst() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 2, perSecond: 1, clock: clock)
        try await budget.acquire()
        try await budget.acquire()
        clock.advance(by: .seconds(60))
        try await budget.acquire()
        try await budget.acquire()
        let third = Task { try await budget.acquire() }
        await clock.waitForSleepers(1)
        #expect(await budget.waitingCount == 1)
        clock.advance(by: .seconds(1))
        try await third.value
    }

    // MARK: Priorities

    @Test func theMostUrgentWaitingWriteGoesFirst() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, perSecond: 1, clock: clock)
        try await budget.acquire()
        let order = Recorder<WriteBudget.Priority>()
        var writes: [Task<Void, any Error>] = []
        for priority in [WriteBudget.Priority.low, .normal, .high] {
            writes.append(Task {
                try await budget.acquire(priority)
                order.append(priority)
            })
            let queued = writes.count
            await waitUntil { await budget.waitingCount == queued }
        }
        for granted in 1...3 {
            clock.advance(by: .seconds(1))
            await waitUntil { order.all.count == granted }
        }
        #expect(order.all == [.high, .normal, .low])
        for write in writes {
            try await write.value
        }
    }

    @Test func writesOfOnePriorityGoInTheOrderTheyCame() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, perSecond: 1, clock: clock)
        try await budget.acquire()
        let order = Recorder<Int>()
        var writes: [Task<Void, any Error>] = []
        for number in 1...3 {
            writes.append(Task {
                try await budget.acquire()
                order.append(number)
            })
            await waitUntil { await budget.waitingCount == number }
        }
        for granted in 1...3 {
            clock.advance(by: .seconds(1))
            await waitUntil { order.all.count == granted }
        }
        #expect(order.all == [1, 2, 3])
        for write in writes {
            try await write.value
        }
    }

    @Test func aLowerPriorityLeavesItsReserveForMoreUrgentWrites() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 3, perSecond: 1, reserves: [.low: 2], clock: clock)
        // Three left, and a low write needs one more than its reserve of two: it goes.
        try await budget.acquire(.low)
        // Two left: the next low write waits.
        let backlog = Task { try await budget.acquire(.low) }
        await waitUntil { await budget.waitingCount == 1 }
        // More urgent writes go at once, past it.
        try await budget.acquire(.high)
        try await budget.acquire(.normal)
        #expect(await budget.waitingCount == 1)
        backlog.cancel()
        await #expect(throws: CancellationError.self) {
            try await backlog.value
        }
    }

    @Test func aReserveAsLargeAsTheBurstStillLetsWritesGo() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 2, perSecond: 1, reserves: [.low: 5], clock: clock)
        // The reserve counts as one: two left is enough for one low write.
        try await budget.acquire(.low)
        try await budget.acquire(.low)
        #expect(clock.sleeps.map(milliseconds) == [1_000])
    }

    // MARK: Exhausting

    @Test func exhaustingEmptiesTheBudget() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 5, perSecond: 2, clock: clock)
        await budget.exhaust()
        try await budget.acquire()
        #expect(clock.sleeps.map(milliseconds) == [500])
    }

    @Test func exhaustingForAWhileHoldsEveryWriteAndRefillsOnlyAfter() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 5, perSecond: 1, clock: clock)
        await budget.exhaust(for: .seconds(10))
        try await budget.acquire(.high)
        #expect(clock.sleeps.map(milliseconds) == [10_000, 1_000])
    }

    @Test func theLongerHoldIsKept() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 1, perSecond: 1, clock: clock)
        await budget.exhaust(for: .seconds(10))
        await budget.exhaust(for: .seconds(3))
        try await budget.acquire()
        #expect(clock.sleeps.map(milliseconds) == [10_000, 1_000])
    }

    // MARK: Cancelling and the clock

    @Test func aCancelledWriteTakesNothing() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, perSecond: 1, clock: clock)
        try await budget.acquire()
        let waiting = Task { try await budget.acquire() }
        await waitUntil { await budget.waitingCount == 1 }
        waiting.cancel()
        await #expect(throws: CancellationError.self) {
            try await waiting.value
        }
        #expect(await budget.waitingCount == 0)
        clock.advance(by: .seconds(1))
        // The refilled write is still there: this one goes without waiting.
        try await budget.acquire()
        #expect(clock.sleeperCount == 0)
    }

    @Test func aClockSetBackDoesntHoldWritesBack() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, perSecond: 1, clock: clock)
        await budget.exhaust()
        clock.advance(by: .seconds(-3_600))
        let write = Task { try await budget.acquire() }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(1))
        try await write.value
    }
}
