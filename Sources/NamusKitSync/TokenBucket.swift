/// A budget's running count: how many sends it holds now, refilled as time passes on the outbox's timeline.
struct TokenBucket: Sendable {
    let budget: Outbox.Budget
    /// The sends the budget holds, as of ``refilledAt``.
    private(set) var tokens: Double
    private var refilledAt: Duration

    /// A hair under a whole send counts as one: refills are counted in floating point.
    private static let slack = 1e-9

    /// A full bucket.
    init(_ budget: Outbox.Budget, at mark: Duration) {
        self.budget = budget
        tokens = Double(budget.burst)
        refilledAt = mark
    }

    /// Takes one send for an item of `priority` if the budget has one for it at `mark`, leaving the reserve that
    /// priority keeps for more urgent items.
    mutating func take(for priority: Outbox.Priority, at mark: Duration) -> Bool {
        refill(at: mark)
        guard tokens + Self.slack >= 1 + budget.reserve(for: priority) else { return false }
        tokens = max(0, tokens - 1)
        return true
    }

    /// Gives back a send that was taken but not used, never above the burst.
    mutating func giveBack(at mark: Duration) {
        refill(at: mark)
        tokens = min(Double(budget.burst), tokens + 1)
    }

    /// Empties the budget, as when a transport says it's rate limited: its count of this client's sends is ahead of
    /// the budget's.
    mutating func empty(at mark: Duration) {
        refill(at: mark)
        tokens = 0
    }

    /// When an item of `priority` can next take a send: `mark` itself when it can then.
    func nextSend(for priority: Outbox.Priority, at mark: Duration) -> Duration {
        let elapsed = max(0, (mark - refilledAt).timeInterval)
        let available = min(Double(budget.burst), tokens + elapsed * budget.perSecond)
        let missing = 1 + budget.reserve(for: priority) - available
        guard missing > Self.slack else { return mark }
        return mark + .seconds(missing / budget.perSecond)
    }

    /// Adds what has refilled since the last refill, never above the burst. A timeline that goes back counts as no
    /// time passing, and the refill goes on from where it now is.
    private mutating func refill(at mark: Duration) {
        if mark > refilledAt {
            tokens = min(Double(budget.burst), tokens + (mark - refilledAt).timeInterval * budget.perSecond)
        }
        refilledAt = mark
    }
}
