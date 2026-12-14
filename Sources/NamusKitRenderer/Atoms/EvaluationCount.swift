import NamusKitLanguage

/// The formulas a run evaluates and the steps they take, counted while a test or a tool measures the work drawing a
/// screen takes: how many, the steps they take together, the most one takes, and how many ran out of steps.
package struct EvaluationCount: Hashable, Sendable {
    /// How many formulas were evaluated.
    package private(set) var evaluations = 0
    /// The steps they took together.
    package private(set) var steps = 0
    /// The most steps one took: the whole budget for one that ran out.
    package private(set) var mostSteps = 0
    /// How many ran out of steps before they had a value.
    package private(set) var exhausted = 0

    /// Nothing counted yet.
    package init() {}

    /// Counts `evaluation`.
    mutating func count(_ evaluation: FormulaEvaluator.Evaluation) {
        evaluations += 1
        steps += evaluation.steps
        mostSteps = max(mostSteps, evaluation.steps)
        if case .failure(.formulaUnavailable(.budgetExhausted)) = evaluation.value { exhausted += 1 }
    }
}
