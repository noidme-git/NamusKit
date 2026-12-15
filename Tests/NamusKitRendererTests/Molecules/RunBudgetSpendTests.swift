import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

/// What a run's budget lets it spend: its actions and not one more, time until its limit and not at it, counted from
/// the run's start and less the time it waits on the person, and the step that spends it told once, every later step
/// that the run has ended. A wait for work outside the app is held to the sooner of its own limit and the run's time,
/// and work the run has no time left for isn't started. Random runs spend it as a plain count of their actions and
/// their time does.
@MainActor
struct RunBudgetSpendTests {
    /// A budget of `actions` and `time` on a clock the test moves, for a run that starts when the clock has run for
    /// `before`.
    func budget(
        actions: Int = 1_000,
        time: Duration = .seconds(600),
        before: Duration = .zero
    ) -> (RunBudget, ManualClock) {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        clock.advance(by: before)
        var limits = RendererLimits.standard
        limits.actionsPerRun = actions
        limits.timePerRun = time
        return (RunBudget(limits, on: stopwatch), clock)
    }

    @Test(arguments: [1, 3])
    func aRunTakesItsActionsAndNotOneMore(_ limit: Int) {
        let (budget, _) = budget(actions: limit)
        for _ in 0..<limit {
            #expect(budget.takeAction() == .goesOn)
        }
        #expect(budget.actionsTaken == limit)
        #expect(budget.takeAction() == .ends(.actions(limit: limit)))
        #expect(budget.takeAction() == .ended)
        #expect(budget.nextStep() == .ended)
        #expect(budget.actionsTaken == limit)
        #expect(budget.spent == .actions(limit: limit))
    }

    /// The time counts from the run's start, not from when the clock started, and a run whose time is spent takes
    /// no next step, an action or not.
    @Test(arguments: [true, false])
    func aRunGoesOnUntilItsTimeIsSpentAndNotAtIt(isAction: Bool) {
        let (budget, clock) = budget(time: .seconds(10), before: .seconds(100))
        clock.advance(by: .seconds(10) - .nanoseconds(1))
        #expect((isAction ? budget.takeAction() : budget.nextStep()) == .goesOn)
        #expect(budget.hold(.seconds(60)) == RunBudget.Hold(limit: .nanoseconds(1), isTheRuns: true))
        clock.advance(by: .nanoseconds(1))
        #expect(budget.hold(.seconds(60)) == nil)
        #expect((isAction ? budget.takeAction() : budget.nextStep()) == .ends(.time(limit: .seconds(10))))
        #expect(budget.takeAction() == .ended)
        #expect(budget.nextStep() == .ended)
    }

    @Test func theTimeARunWaitsOnThePersonIsntCounted() async {
        let (budget, clock) = budget(time: .seconds(10))
        clock.advance(by: .seconds(4))
        await budget.onThePerson { clock.advance(by: .seconds(60 * 60)) }
        clock.advance(by: .seconds(1))
        #expect(budget.timeTaken == .seconds(5))
        #expect(budget.hold(.seconds(60)) == RunBudget.Hold(limit: .seconds(5), isTheRuns: true))
        #expect(budget.takeAction() == .goesOn)
    }

    /// A wait on the person that ends by throwing, as when its screen leaves, isn't counted either.
    @Test func aWaitOnThePersonThatThrowsIsntCountedEither() async {
        struct Left: Error {}
        let (budget, clock) = budget(time: .seconds(10))
        await #expect(throws: Left.self) {
            try await budget.onThePerson {
                clock.advance(by: .seconds(60))
                throw Left()
            }
        }
        #expect(budget.timeTaken == .zero)
    }

    /// A wait for work outside the app is held to the work's own limit, a tie included, or to the time the run has
    /// left when that's sooner; once the run's time is spent, the work isn't started.
    @Test func aWaitForWorkIsHeldToTheSoonerOfItsLimitAndTheRunsTime() {
        let (budget, clock) = budget(time: .seconds(10))
        #expect(budget.hold(.seconds(5)) == RunBudget.Hold(limit: .seconds(5), isTheRuns: false))
        #expect(budget.hold(.seconds(10)) == RunBudget.Hold(limit: .seconds(10), isTheRuns: false))
        #expect(budget.hold(.seconds(60)) == RunBudget.Hold(limit: .seconds(10), isTheRuns: true))
        clock.advance(by: .seconds(4))
        #expect(budget.hold(.seconds(5)) == RunBudget.Hold(limit: .seconds(5), isTheRuns: false))
        #expect(budget.hold(.seconds(60)) == RunBudget.Hold(limit: .seconds(6), isTheRuns: true))
        clock.advance(by: .seconds(6))
        #expect(budget.hold(.seconds(5)) == nil)
        clock.advance(by: .seconds(1))
        #expect(budget.hold(.seconds(5)) == nil)
    }

    /// A run given no time, or less, as an app may tighten the bound, takes no step and starts no work.
    @Test(arguments: [Duration.zero, .seconds(-1)])
    func aRunWithNoTimeTakesNoStepAndStartsNoWork(_ time: Duration) {
        let (budget, _) = budget(time: time)
        #expect(budget.hold(.seconds(5)) == nil)
        #expect(budget.takeAction() == .ends(.time(limit: time)))
        #expect(budget.actionsTaken == 0)
    }

    // MARK: Random runs

    /// A step of a random run.
    enum Move {
        case takeAction, nextStep, clock(Duration), person(Duration), hold(Duration)
    }

    /// The budget's rules as a plain count: the actions taken and the time on the clock outside the person's waits.
    struct Count {
        let actions: Int
        let time: Duration
        var taken = 0
        var timeTaken = Duration.zero
        var spent: RunBudget.Spent?

        mutating func nextStep() -> RunBudget.Step {
            guard spent == nil else { return .ended }
            guard timeTaken < time else {
                spent = .time(limit: time)
                return .ends(.time(limit: time))
            }
            return .goesOn
        }

        mutating func takeAction() -> RunBudget.Step {
            let step = nextStep()
            guard step == .goesOn else { return step }
            guard taken < actions else {
                spent = .actions(limit: actions)
                return .ends(.actions(limit: actions))
            }
            taken += 1
            return .goesOn
        }
    }

    /// A random move: mostly actions, then the clock moving, the person taking their time, waits for work and steps
    /// that aren't actions.
    static func move(_ generator: inout SeededRandomNumberGenerator) -> Move {
        switch Int.random(in: 0..<11, using: &generator) {
        case 0..<5: .takeAction
        case 5: .nextStep
        case 6..<9: .clock(.milliseconds(Int.random(in: 0...3_000, using: &generator)))
        case 9: .person(.milliseconds(Int.random(in: 0...60_000, using: &generator)))
        default: .hold(.seconds(Int.random(in: 0...12, using: &generator)))
        }
    }

    /// Plays `move` on `budget`, its `clock` and `count`, and says what went against the count, or nil. `holds` counts
    /// how each wait for work was held.
    func play(
        _ move: Move,
        on budget: RunBudget,
        _ clock: ManualClock,
        _ count: inout Count,
        holds: inout [String: Int]
    ) async -> String? {
        switch move {
        case .takeAction:
            let (step, counted) = (budget.takeAction(), count.takeAction())
            if step != counted { return "took \(step), the count \(counted)" }
        case .nextStep:
            let (step, counted) = (budget.nextStep(), count.nextStep())
            if step != counted { return "stepped \(step), the count \(counted)" }
        case .clock(let duration):
            clock.advance(by: duration)
            count.timeTaken += duration
        case .person(let duration):
            await budget.onThePerson { clock.advance(by: duration) }
        case .hold(let limit):
            return held(budget.hold(limit), for: limit, count, holds: &holds)
        }
        guard budget.timeTaken == count.timeTaken, budget.actionsTaken == count.taken else {
            return "took \(budget.actionsTaken) in \(budget.timeTaken), the count \(count.taken) in \(count.timeTaken)"
        }
        return nil
    }

    /// What went against the count when the budget held a wait for work whose own time limit is `limit` with `hold`,
    /// or nil: the sooner of that limit and the run's time left, the work's own on a tie, and none once the run's time
    /// is spent.
    func held(_ hold: RunBudget.Hold?, for limit: Duration, _ count: Count, holds: inout [String: Int]) -> String? {
        let timeLeft = count.time - count.timeTaken
        let kind = switch hold?.isTheRuns {
        case nil: "none"
        case true?: "the run's"
        case false?: "its own"
        }
        holds[kind, default: 0] += 1
        let isAsCounted = if let hold {
            timeLeft > .zero && hold.limit == min(limit, timeLeft) && hold.isTheRuns == (timeLeft < limit)
        } else {
            timeLeft <= .zero
        }
        return isAsCounted ? nil : "held by \(kind) for \(limit), with \(timeLeft) left"
    }

    /// Random runs of actions, steps that aren't actions, the clock moving, the person taking their time and waits for
    /// work, against random limits: at every step the budget says what the plain count says, every wait it holds ends
    /// by the run's time and its own limit, at the sooner of the two, and the runs end by their actions, by their time
    /// and not at all.
    @Test func randomRunsSpendTheirBudgetAsAPlainCountDoes() async {
        var generator = SeededRandomNumberGenerator(seed: 0x0B0D_6E75)
        var failures: [String] = []
        var endings: [String: Int] = [:]
        var holds: [String: Int] = [:]
        for run in 0..<400 {
            let actions = Int.random(in: 1...12, using: &generator)
            let time = Duration.seconds(Int.random(in: 1...30, using: &generator))
            let (budget, clock) = budget(actions: actions, time: time)
            var count = Count(actions: actions, time: time)
            var moves: [Move] = []
            for _ in 0..<Int.random(in: 1...40, using: &generator) {
                let move = Self.move(&generator)
                moves.append(move)
                if let problem = await play(move, on: budget, clock, &count, holds: &holds) {
                    failures.append("run \(run), \(actions) actions, \(time), \(moves): \(problem)")
                    break
                }
            }
            let ending = switch count.spent {
            case .actions: "actions"
            case .time: "time"
            case nil: "none"
            }
            endings[ending, default: 0] += 1
        }
        #expect(failures.isEmpty, "\(failures.count) runs: \(failures.prefix(3))")
        // Every kind of ending and of hold was reached, so the runs tested each edge.
        for ending in ["actions", "time", "none"] {
            #expect(endings[ending, default: 0] > 0, "no run ended by \(ending): \(endings)")
        }
        for hold in ["its own", "the run's", "none"] {
            #expect(holds[hold, default: 0] > 0, "no wait was held by \(hold): \(holds)")
        }
    }
}
