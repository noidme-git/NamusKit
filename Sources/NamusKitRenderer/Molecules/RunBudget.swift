import NamusKitCore

/// What one run may still spend: the actions it may take and the time it may take on the app's clock, each counted
/// across every list it runs, its `then`, `catch` and `finally` and the named lists it runs, so one budget bounds the
/// whole run however its lists fan out.
///
/// The time the run waits on the person isn't counted, as they're never hurried: a permission's prompt, the share
/// sheet, a link's question and a capability that states no timeout. Each wait for work outside the app is held to
/// the time the run has left, so no wait outlives its run. Once either the actions or the time is spent the run ends
/// for good: the step that spent it learns so once, and every later step that the run has ended.
@MainActor
final class RunBudget {
    /// What a run spent, which ended it.
    enum Spent: Hashable {
        /// Every action one run may take, `limit` of them.
        case actions(limit: Int)
        /// All the time one run may take, `limit`.
        case time(limit: Duration)
    }

    /// Whether a run may take its next step.
    enum Step: Hashable {
        /// It may.
        case goesOn
        /// It may not: it has spent its budget now, and ends here.
        case ends(Spent)
        /// It may not: it ended before.
        case ended
    }

    /// What holds a wait for work outside the app: the work's own time limit, or the time the run has left when that's
    /// sooner.
    struct Hold: Hashable {
        /// How long the wait may take.
        let limit: Duration
        /// Whether `limit` is the time the run has left, so the run ends when it passes, rather than the work's own.
        let isTheRuns: Bool
    }

    private let actionLimit: Int
    private let timeLimit: Duration
    private let stopwatch: Stopwatch
    /// When the run started, on the stopwatch.
    private let start: Duration
    /// How long the run has waited on the person.
    private var timeOnThePerson = Duration.zero
    /// How many actions the run has taken.
    private(set) var actionsTaken = 0
    /// What ended the run; nil while it goes on.
    private(set) var spent: Spent?

    /// A budget of `limits`' `actionsPerRun` and `timePerRun`, for a run that starts now on `stopwatch`.
    init(_ limits: RendererLimits, on stopwatch: Stopwatch) {
        actionLimit = limits.actionsPerRun
        timeLimit = limits.timePerRun
        self.stopwatch = stopwatch
        start = stopwatch.elapsed
    }

    /// The time the run has taken so far, less the time it waited on the person.
    var timeTaken: Duration {
        stopwatch.elapsed - start - timeOnThePerson
    }

    /// What holds a wait for work outside the app whose own time limit is `limit`: that limit, or the time the run
    /// has left when that's sooner; nil when the run has no time left, so work it has no time for isn't started.
    func hold(_ limit: Duration) -> Hold? {
        let timeLeft = timeLimit - timeTaken
        guard timeLeft > .zero else { return nil }
        return timeLeft < limit ? Hold(limit: timeLeft, isTheRuns: true) : Hold(limit: limit, isTheRuns: false)
    }

    /// Takes one action, when the run has an action and time left.
    func takeAction() -> Step {
        let step = nextStep()
        guard step == .goesOn else { return step }
        guard actionsTaken < actionLimit else { return end(.actions(limit: actionLimit)) }
        actionsTaken += 1
        return .goesOn
    }

    /// Whether the run may take its next step, when that step isn't an action of its own, such as going on to an
    /// action's `then` once its effect ends: it may while it has time left.
    func nextStep() -> Step {
        guard spent == nil else { return .ended }
        guard timeTaken < timeLimit else { return end(.time(limit: timeLimit)) }
        return .goesOn
    }

    /// Waits for `wait`, the person's own answer, without counting the time it takes against the run.
    func onThePerson<Output>(_ wait: () async throws -> Output) async rethrows -> Output {
        let started = stopwatch.elapsed
        defer { timeOnThePerson += stopwatch.elapsed - started }
        return try await wait()
    }

    /// Ends the run, spent.
    private func end(_ spent: Spent) -> Step {
        self.spent = spent
        return .ends(spent)
    }
}
