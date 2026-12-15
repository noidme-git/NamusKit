import Foundation
import Testing
@testable import NamusKitLanguage

/// The step budget bounds what a formula costs, native work included: every element a list function visits or copies,
/// every element or field an equality compares, and every run of text a text function walks, each checked at the
/// exact number of steps a formula takes and one fewer.
@Suite struct FormulaBudgetTests {
    /// A thousand integers, a 6,400-scalar text, and an empty list.
    let scope = EvaluationScope().binding(.screen, to: .record([
        "quantity": .integer(2),
        "big": .list((0..<1_000).map { Value.integer($0) }),
        "long": .string(String(repeating: "a", count: 6_400)),
        "empty": .list([])
    ]))

    func evaluate(_ source: String, steps: Int) throws(LanguageError) -> Value {
        var limits = Limits.standard
        limits.formulaSteps = steps
        return try FormulaEvaluator(limits: limits).evaluate(Formula(parsing: source), in: scope)
    }

    /// Whether `source` runs in exactly `steps` steps: it has a value with that budget, and none with one fewer.
    func costs(_ source: String, _ steps: Int) -> Bool {
        let fits = (try? evaluate(source, steps: steps)) != nil
        let short: Bool
        do {
            _ = try evaluate(source, steps: steps - 1)
            short = false
        } catch {
            short = error == .formulaUnavailable(.budgetExhausted)
        }
        return fits && short
    }

    @Test func eachSyntaxNodeIsAStep() {
        // The member, then the name it's read from.
        #expect(costs("screen.quantity", 2))
        #expect(costs("screen.quantity + 1", 4))
    }

    @Test func containsPaysForEveryElementItVisits() {
        // The call, the list's path (2), the needle, then one step for each of the 1,000 elements.
        #expect(costs("contains(screen.big, 1000)", 1_004))
    }

    @Test func takePaysForEveryElementItCopies() {
        // The call, the list's path (2), the count, then the 600 elements copied.
        #expect(costs("take(screen.big, 600)", 604))
    }

    @Test func equalityPaysForEveryElementItCompares() {
        // The operator, both paths (2 each), then the 1,000 pairs of elements.
        #expect(costs("screen.big == screen.big", 1_005))
    }

    @Test func textFunctionsPayForTheTextTheyWalk() {
        // The call, the path (2), then one step for every 64 scalars of the 6,400, and one more.
        #expect(costs("length(screen.long)", 104))
        #expect(costs("isBlank(screen.long)", 104))
    }

    @Test func aSearchPaysForTheTextTimesTheQuery() {
        // The call, the path (2), the query, then 101 steps of text for each of the query's one.
        #expect(costs("search(screen.long, 'b')", 105))
    }

    /// An evaluation says the steps it took, native work included: the least budget it has a value in.
    @Test(arguments: [
        ("screen.quantity + 1", 4),
        ("contains(screen.big, 1000)", 1_004),
        ("take(screen.big, 600)", 604),
        ("screen.big == screen.big", 1_005),
        ("length(screen.long)", 104),
        ("search(screen.long, 'b')", 105)
    ])
    func anEvaluationSaysTheStepsItTook(_ source: String, _ steps: Int) throws {
        let evaluation = FormulaEvaluator().evaluation(of: try Formula(parsing: source), in: scope)
        #expect(evaluation.steps == steps)
        #expect(costs(source, evaluation.steps))
    }

    @Test func anEvaluationThatRunsOutTookTheWholeBudget() throws {
        let formula = try Formula(parsing: "count(screen.big, contains(screen.big, it))")
        let evaluation = FormulaEvaluator().evaluation(of: formula, in: scope)
        #expect(evaluation.steps == Limits.standard.formulaSteps)
        #expect(evaluation.value == .failure(.formulaUnavailable(.budgetExhausted)))
    }

    @Test func aListSearchedForEachOfItsElementsRunsOutOfBudget() {
        // A million comparisons once cost about 3,000 steps; each is now a step.
        #expect(throws: LanguageError.formulaUnavailable(.budgetExhausted)) {
            try evaluate("count(screen.big, contains(screen.big, it))", steps: Limits.standard.formulaSteps)
        }
    }

    @Test func anEmptySumIsItsZero() throws {
        #expect(try evaluate("sum(screen.empty, it)", steps: 100) == .integer(0))
        #expect(try evaluate("sum(screen.empty, it, 0.5)", steps: 100) == .decimal(Decimal(string: "0.5")!))
        let zero = Value.money(amount: 0, currencyCode: "EUR")
        #expect(try evaluate("sum(screen.empty, it, money(0.00, 'EUR'))", steps: 100) == zero)
        let shipping = Value.money(amount: 5, currencyCode: "EUR")
        #expect(
            try evaluate("sum(screen.empty, it, money(0.00, 'EUR')) + money(5, 'EUR')", steps: 100) == shipping
        )
        // A list with elements sums them, and never reads its zero.
        #expect(try evaluate("sum(take(screen.big, 4), it, 1 / 0)", steps: 100) == .integer(6))
    }
}

/// Integers in formulas are 64-bit, as content carries them, with overflow failing closed at both ends.
@Suite struct FormulaIntegerTests {
    func evaluate(_ source: String) throws(LanguageError) -> Value {
        try FormulaEvaluator().evaluate(Formula(parsing: source), in: EvaluationScope())
    }

    @Test func theLargestIntegerIsReachedAndNotPassed() throws {
        #expect(try evaluate("922337203685477580 * 10 + 7") == .integer(.max))
        #expect(throws: LanguageError.formulaUnavailable(.overflow)) { try evaluate("922337203685477580 * 10 + 8") }
        #expect(try evaluate("-922337203685477580 * 10 - 8") == .integer(.min))
        #expect(throws: LanguageError.formulaUnavailable(.overflow)) { try evaluate("-922337203685477580 * 10 - 9") }
    }

    @Test func anIntegerLiteralHasAtMostEighteenDigits() {
        #expect((try? Formula(parsing: "999999999999999999")) != nil)
        #expect((try? Formula(parsing: "9999999999999999999")) == nil)
    }
}
