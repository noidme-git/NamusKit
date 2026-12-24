import NamusKitCore

/// Paces writes to a server that limits how fast a client may write: a token bucket.
///
/// The budget starts full, with ``burst`` writes that can go at once, and refills by ``refillPerSecond`` writes each
/// second, never above the burst. ``acquire(_:)`` takes one write from it, waiting until there is one.
///
/// When writes wait, the most urgent go first, and writes of one priority go in the order they came. A priority can
/// also leave part of the budget for more urgent writes, so that a message the user just typed goes at once even
/// while a backlog of background writes drains.
///
/// Servers often count writes per network address, so other devices behind the same address spend the same budget.
/// When a server refuses a write as too many, call ``exhaust(for:)``: its count is ahead of the client's.
///
/// ``APIClient`` paces the endpoints that are writes (see ``Endpoint/isWrite``) and does all of this itself. It takes
/// a write for every request that reaches the server, one a middleware sends again included, and gives back a write
/// whose request never left the device.
///
/// ```swift
/// let budget = WriteBudget(burst: 30, refillPerSecond: 1.5, reserves: [.low: 10])
/// try await budget.acquire(.high)
/// ```
public actor WriteBudget {
    /// How urgent a write is. Waiting writes go from the most urgent to the least.
    public enum Priority: Sendable, Comparable {
        /// Background work, such as resending or syncing.
        case low

        /// Most writes.
        case normal

        /// What someone is waiting for, such as a message they just sent.
        case high

        /// The priority's name, for logs.
        var logName: String {
            switch self {
            case .low: "low"
            case .normal: "normal"
            case .high: "high"
            }
        }
    }

    /// How many writes can go at once when the budget is full.
    public private(set) var burst: Int

    /// How many writes are added back to the budget each second.
    public private(set) var refillPerSecond: Double

    private struct Waiter {
        let id: UInt64
        let priority: Priority
        let continuation: CheckedContinuation<Bool, Never>
    }

    /// A hair under a whole write counts as one: refills are counted in floating point.
    private static let slack = 1e-9

    /// How many writes each priority leaves for more urgent ones, as given: ``reserve(for:)`` holds them to the burst.
    private let reserves: [Priority: Int]
    private let stopwatch: Stopwatch
    private var tokens: Double
    private var refilledAt: Duration
    private var heldUntil: Duration?
    private var waiters: [Waiter] = []
    private var waiterWatchers = CountWatchers()
    private var lastWaiterID: UInt64 = 0
    private var timer: Task<Void, Never>?
    private let log: Log

    /// Creates a full budget.
    ///
    /// - Parameters:
    ///   - burst: How many writes can go at once when the budget is full; at least 1.
    ///   - refillPerSecond: How many writes are added back each second; more than 0.
    ///   - reserves: How many writes each priority leaves in the budget for more urgent ones. With `[.low: 10]`, a
    ///     low-priority write goes only while more than 10 are left. A reserve for ``Priority/high`` is ignored, and
    ///     one as large as the burst counts as one less, so every priority can still go.
    ///   - clock: The clock that times the refills.
    ///   - log: Where the budget logs, under "api.write-budget", the writes it lets go, holds, takes back and gives
    ///     back, and how many are left.
    public init(
        burst: Int,
        refillPerSecond: Double,
        reserves: [Priority: Int] = [:],
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        Self.checkPace(burst: burst, refillPerSecond: refillPerSecond)
        self.burst = burst
        self.refillPerSecond = refillPerSecond
        self.reserves = reserves
        let stopwatch = Stopwatch(clock)
        self.stopwatch = stopwatch
        tokens = Double(burst)
        refilledAt = stopwatch.elapsed
        var log = log
        log.category = "api.write-budget"
        self.log = log
    }

    deinit {
        timer?.cancel()
    }

    /// Takes one write from the budget, waiting until there is one for `priority`.
    ///
    /// - Parameter priority: How urgent the write is.
    /// - Throws: `CancellationError` when the waiting task is cancelled. The write then takes nothing from the budget.
    public func acquire(_ priority: Priority = .normal) async throws(CancellationError) {
        lastWaiterID &+= 1
        let id = lastWaiterID
        let granted = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                guard !Task.isCancelled else {
                    continuation.resume(returning: false)
                    return
                }
                enqueue(Waiter(id: id, priority: priority, continuation: continuation))
                release()
            }
        } onCancel: {
            Task { await self.withdraw(id) }
        }
        guard granted else {
            log.debug("A \(public: priority.logName) write was cancelled before it could go")
            throw CancellationError()
        }
    }

    /// Empties the budget, so the next write waits for a refill, and holds every write for `duration` first, with
    /// nothing refilling meanwhile.
    ///
    /// Call it when the server refuses a write as too many, with the wait its `Retry-After` header asks for.
    ///
    /// - Parameter duration: How long to hold every write before the budget starts to refill.
    public func exhaust(for duration: Duration = .zero) {
        let now = stopwatch.elapsed
        refill(at: now)
        tokens = 0
        if duration > .zero {
            heldUntil = max(heldUntil ?? now, now + duration)
        }
        if duration > .zero {
            log.notice("Emptied the budget, and holding every write for \(duration)")
        } else {
            log.info("Emptied the budget")
        }
        release()
    }

    /// Changes how many writes the budget holds when full and how fast it refills, keeping what it has spent: the
    /// writes taken and not yet refilled stay taken, out of the new burst, and the writes waiting go at the new pace.
    /// While writes are held, the budget stays empty until the hold ends, as the server's count is full.
    ///
    /// - Parameters:
    ///   - burst: How many writes can go at once when the budget is full; at least 1.
    ///   - refillPerSecond: How many writes are added back each second; more than 0.
    /// - Returns: Whether the pace changed.
    @discardableResult
    package func setPace(burst: Int, refillPerSecond: Double) -> Bool {
        Self.checkPace(burst: burst, refillPerSecond: refillPerSecond)
        guard burst != self.burst || refillPerSecond != self.refillPerSecond else { return false }
        refill(at: stopwatch.elapsed)
        if heldUntil == nil {
            tokens = min(Double(burst), max(0, tokens - Double(self.burst - burst)))
        }
        self.burst = burst
        self.refillPerSecond = refillPerSecond
        log.debug("Changed the pace to \(burst) at once, then \(refillPerSecond) a second: \(availableCount) left")
        release()
        return true
    }

    /// Gives back a write that was taken but never sent, so that it doesn't count against the budget.
    ///
    /// The budget never goes above the burst. While writes are held, the server has just said its count is full,
    /// which the write never reached, so nothing is given back.
    func refund() {
        refill(at: stopwatch.elapsed)
        guard heldUntil == nil else {
            log.debug("Kept a write that never left: writes are held")
            return
        }
        tokens = min(Double(burst), tokens + 1)
        log.debug("Gave back a write that never left: \(availableCount) left")
        release()
    }

    /// How many writes are waiting.
    var waitingCount: Int {
        waiters.count
    }

    /// Returns once at least `count` writes are waiting, so a test can go on only after the writes it started queued.
    func waitForWaiters(_ count: Int) async {
        guard waiters.count < count else { return }
        await withCheckedContinuation { waiterWatchers.add($0, for: count) }
    }

    /// Queues `waiter` behind every write at least as urgent.
    private func enqueue(_ waiter: Waiter) {
        let index = waiters.firstIndex { $0.priority < waiter.priority } ?? waiters.endIndex
        waiters.insert(waiter, at: index)
        log.debug("A \(public: waiter.priority.logName) write joined the queue: \(waiters.count) waiting")
        waiterWatchers.resume(reaching: waiters.count)
    }

    /// Takes a cancelled write out of the queue, if it's still waiting.
    private func withdraw(_ id: UInt64) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(returning: false)
        release()
    }

    /// Lets every waiting write the budget has room for go, in order, and sets a timer for when the next one can.
    private func release() {
        let now = stopwatch.elapsed
        refill(at: now)
        if heldUntil == nil {
            while let first = waiters.first, tokens + Self.slack >= 1 + reserve(for: first.priority) {
                tokens -= 1
                waiters.removeFirst().continuation.resume(returning: true)
                log.debug("Let a \(public: first.priority.logName) write go: \(availableCount) left")
            }
        }
        guard let first = waiters.first else {
            timer?.cancel()
            timer = nil
            return
        }
        if let heldUntil {
            schedule(at: heldUntil)
        } else {
            let missing = 1 + reserve(for: first.priority) - tokens
            schedule(at: now + .seconds(missing / refillPerSecond))
        }
    }

    /// Adds what has refilled since the last refill, never above the burst. Nothing refills while writes are held,
    /// and a clock set back counts as no time passing, so the refill goes on from where the clock now is.
    private func refill(at now: Duration) {
        var start = refilledAt
        if let held = heldUntil {
            if now < held {
                refilledAt = now
                return
            }
            start = max(start, held)
            heldUntil = nil
        }
        if now > start {
            tokens = min(Double(burst), tokens + (now - start).timeInterval * refillPerSecond)
        }
        refilledAt = now
    }

    /// How many whole writes the budget holds now.
    private var availableCount: Int {
        Int(tokens + Self.slack)
    }

    /// How many writes `priority` leaves for more urgent ones: none for ``Priority/high``, and at most one less than
    /// the burst, so every priority can still go.
    private func reserve(for priority: Priority) -> Double {
        priority == .high ? 0 : Double(min(max(0, reserves[priority, default: 0]), burst - 1))
    }

    /// Stops on a pace no budget can keep: no write at once, or no refill.
    private static func checkPace(burst: Int, refillPerSecond: Double) {
        precondition(burst >= 1, "A write budget needs a burst of at least one write.")
        precondition(
            refillPerSecond > 0 && refillPerSecond.isFinite,
            "A write budget needs a positive, finite refill rate."
        )
    }

    /// Runs ``release()`` again at `mark`, in place of any timer set before.
    private func schedule(at mark: Duration) {
        timer?.cancel()
        timer = Task { [stopwatch, weak self] in
            do {
                try await stopwatch.sleep(until: mark)
            } catch {
                return
            }
            await self?.release()
        }
    }
}
