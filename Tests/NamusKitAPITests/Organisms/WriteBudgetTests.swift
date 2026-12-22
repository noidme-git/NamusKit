import Testing
@testable import NamusKitAPI

@Suite(.timeLimit(.minutes(1)))
struct WriteBudgetTests {
    // MARK: Burst and refill

    @Test func theBurstGoesAtOnce() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 3, refillPerSecond: 1, clock: clock)
        for _ in 0..<3 {
            try await budget.acquire()
        }
        #expect(clock.sleeps.isEmpty)
    }

    @Test func afterTheBurstEachWriteWaitsForItsRefill() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 2, refillPerSecond: 4, clock: clock)
        for _ in 0..<4 {
            try await budget.acquire()
        }
        #expect(clock.sleeps.map(milliseconds) == [250, 250])
    }

    @Test func aRefillNeverGoesAboveTheBurst() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 2, refillPerSecond: 1, clock: clock)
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
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        try await budget.acquire()
        let order = Recorder<WriteBudget.Priority>()
        var writes: [Task<Void, any Error>] = []
        for priority in [WriteBudget.Priority.low, .normal, .high] {
            writes.append(Task {
                try await budget.acquire(priority)
                order.append(priority)
            })
            await budget.waitForWaiters(writes.count)
        }
        for granted in 1...3 {
            clock.advance(by: .seconds(1))
            await order.waitForCount(granted)
        }
        #expect(order.all == [.high, .normal, .low])
        for write in writes {
            try await write.value
        }
    }

    @Test func writesOfOnePriorityGoInTheOrderTheyCame() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        try await budget.acquire()
        let order = Recorder<Int>()
        var writes: [Task<Void, any Error>] = []
        for number in 1...3 {
            writes.append(Task {
                try await budget.acquire()
                order.append(number)
            })
            await budget.waitForWaiters(number)
        }
        for granted in 1...3 {
            clock.advance(by: .seconds(1))
            await order.waitForCount(granted)
        }
        #expect(order.all == [1, 2, 3])
        for write in writes {
            try await write.value
        }
    }

    @Test func aLowerPriorityLeavesItsReserveForMoreUrgentWrites() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 3, refillPerSecond: 1, reserves: [.low: 2], clock: clock)
        // Three left, and a low write needs one more than its reserve of two: it goes.
        try await budget.acquire(.low)
        // Two left: the next low write waits.
        let backlog = Task { try await budget.acquire(.low) }
        await budget.waitForWaiters(1)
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
        let budget = WriteBudget(burst: 2, refillPerSecond: 1, reserves: [.low: 5], clock: clock)
        // The reserve counts as one: two left is enough for one low write.
        try await budget.acquire(.low)
        try await budget.acquire(.low)
        #expect(clock.sleeps.map(milliseconds) == [1_000])
    }

    // MARK: Exhausting

    @Test func exhaustingEmptiesTheBudget() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 5, refillPerSecond: 2, clock: clock)
        await budget.exhaust()
        try await budget.acquire()
        #expect(clock.sleeps.map(milliseconds) == [500])
    }

    @Test func exhaustingForAWhileHoldsEveryWriteAndRefillsOnlyAfter() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 5, refillPerSecond: 1, clock: clock)
        await budget.exhaust(for: .seconds(10))
        try await budget.acquire(.high)
        #expect(clock.sleeps.map(milliseconds) == [10_000, 1_000])
    }

    @Test func theLongerHoldIsKept() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        await budget.exhaust(for: .seconds(10))
        await budget.exhaust(for: .seconds(3))
        try await budget.acquire()
        #expect(clock.sleeps.map(milliseconds) == [10_000, 1_000])
    }

    // MARK: Cancelling

    @Test func aCancelledWriteTakesNothing() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        try await budget.acquire()
        let waiting = Task { try await budget.acquire() }
        await budget.waitForWaiters(1)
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

    // MARK: Giving writes back

    @Test func aWriteGivenBackCanGoAgainAtOnce() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        try await budget.acquire()
        await budget.refund()
        try await budget.acquire()
        #expect(clock.sleeps.isEmpty)
    }

    @Test func aWriteGivenBackLetsAWaitingWriteGo() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        try await budget.acquire()
        let waiting = Task { try await budget.acquire() }
        await budget.waitForWaiters(1)
        await budget.refund()
        try await waiting.value
        #expect(await budget.waitingCount == 0)
    }

    @Test func givingWritesBackNeverGoesAboveTheBurst() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 2, refillPerSecond: 1, clock: clock)
        await budget.refund()
        await budget.refund()
        for _ in 0..<3 {
            try await budget.acquire()
        }
        #expect(clock.sleeps.map(milliseconds) == [1_000])
    }

    @Test func aWriteGivenBackWhileWritesAreHeldIsDropped() async throws {
        let clock = ImmediateClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        try await budget.acquire()
        await budget.exhaust(for: .seconds(5))
        await budget.refund()
        try await budget.acquire()
        #expect(clock.sleeps.map(milliseconds) == [5_000, 1_000])
    }

    // MARK: The limit

    /// For random arrivals, priorities, reserves, refunds and refusals, the writes granted by any moment, less those
    /// given back, never outrun the burst plus what has refilled since the start.
    @Test(arguments: [1, 2, 3, 4, 5, 6, 7, 8] as [UInt64])
    func grantedWritesNeverOutrunTheBurstAndTheRefill(seed: UInt64) async throws {
        var random = SeededGenerator(seed: seed)
        let clock = ImmediateClock()
        let burst = Int.random(in: 1...6, using: &random)
        let rate = Double.random(in: 0.25...5, using: &random)
        let reserves: [WriteBudget.Priority: Int] = [
            .low: Int.random(in: 0...burst, using: &random),
            .normal: Int.random(in: 0...burst, using: &random)
        ]
        let budget = WriteBudget(burst: burst, refillPerSecond: rate, reserves: reserves, clock: clock)
        let priorities: [WriteBudget.Priority] = [.low, .normal, .high]
        var outstanding = 0
        for _ in 0..<300 {
            clock.advance(by: .milliseconds(Int.random(in: 0...1_500, using: &random)))
            switch Int.random(in: 0..<10, using: &random) {
            case 0 where outstanding > 0:
                await budget.refund()
                outstanding -= 1
            case 1:
                await budget.exhaust(for: .milliseconds(Int.random(in: 0...3_000, using: &random)))
            default:
                try await budget.acquire(priorities[Int.random(in: 0..<3, using: &random)])
                outstanding += 1
                let ceiling = Double(burst) + clock.now.offset.timeInterval * rate
                #expect(Double(outstanding) <= ceiling + 1e-6, "seed \(seed): \(outstanding) writes by \(clock.now)")
            }
        }
    }

    // MARK: The clock

    @Test func aClockSetBackDoesntHoldWritesBack() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
        await budget.exhaust()
        clock.advance(by: .seconds(-3_600))
        let write = Task { try await budget.acquire() }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(1))
        try await write.value
    }
}

/// A seeded random number generator (SplitMix64), so a run that finds a problem can be repeated.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
