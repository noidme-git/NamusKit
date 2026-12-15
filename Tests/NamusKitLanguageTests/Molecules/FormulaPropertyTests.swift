import Foundation
import Testing
@testable import NamusKitLanguage

/// The evaluator over many generated integer formulas, against a plain reference: it agrees with the reference's
/// value or failure, gives the same outcome every time, ends within a budget of one step a node, and with one step
/// fewer never gives a value.
@Suite struct FormulaPropertyTests {
    /// A generated formula: integers, negation and the five arithmetic operators.
    indirect enum Term: CustomStringConvertible {
        case integer(Int)
        case negated(Term)
        case binary(Character, Term, Term)

        /// The formula's text, every operation in parentheses.
        var description: String {
            switch self {
            case .integer(let value): "\(value)"
            case .negated(let operand): "-(\(operand))"
            case .binary(let symbol, let lhs, let rhs): "(\(lhs) \(symbol) \(rhs))"
            }
        }

        /// The syntax nodes the formula parses into.
        var nodes: Int {
            switch self {
            case .integer: 1
            case .negated(let operand): 1 + operand.nodes
            case .binary(_, let lhs, let rhs): 1 + lhs.nodes + rhs.nodes
            }
        }

        /// The reference value: 64-bit integers, evaluated left to right, failing at the first overflow or division
        /// by zero.
        var reference: Result<Int, LanguageError.FormulaFailure> {
            switch self {
            case .integer(let value):
                return .success(value)
            case .negated(let operand):
                return operand.reference.flatMap { value in
                    let (result, overflow) = Int.zero.subtractingReportingOverflow(value)
                    return overflow ? .failure(.overflow) : .success(result)
                }
            case .binary(let symbol, let lhs, let rhs):
                return lhs.reference.flatMap { left in
                    rhs.reference.flatMap { right in Self.apply(symbol, left, right) }
                }
            }
        }

        private static func apply(
            _ symbol: Character,
            _ left: Int,
            _ right: Int
        ) -> Result<Int, LanguageError.FormulaFailure> {
            if symbol == "/" || symbol == "%", right == 0 { return .failure(.divisionByZero) }
            let (result, overflow) = switch symbol {
            case "+": left.addingReportingOverflow(right)
            case "-": left.subtractingReportingOverflow(right)
            case "*": left.multipliedReportingOverflow(by: right)
            case "/": left.dividedReportingOverflow(by: right)
            default: left.remainderReportingOverflow(dividingBy: right)
            }
            return overflow ? .failure(.overflow) : .success(result)
        }
    }

    /// A seeded generator, so every run tries the same formulas and a failure can be replayed.
    struct SplitMix: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// Leaves that reach the edges: zero, one, small numbers and the largest literal a formula may hold.
    static let leaves = [0, 1, 2, 3, 7, 10, 1_000, 65_536, 4_294_967_296, 999_999_999_999_999_999]
    /// The arithmetic operators.
    static let symbols: [Character] = ["+", "-", "*", "/", "%"]

    static func term(depth: Int, using generator: inout SplitMix) -> Term {
        guard depth > 0, Int.random(in: 0..<4, using: &generator) > 0 else {
            return .integer(leaves.randomElement(using: &generator) ?? 0)
        }
        if Int.random(in: 0..<6, using: &generator) == 0 {
            return .negated(term(depth: depth - 1, using: &generator))
        }
        let symbol = symbols.randomElement(using: &generator) ?? "+"
        return .binary(symbol, term(depth: depth - 1, using: &generator), term(depth: depth - 1, using: &generator))
    }

    /// A generated formula short enough for a definition: at most the standard limits' formula length.
    static func fittingTerm(depth: Int, using generator: inout SplitMix) -> Term {
        var term = term(depth: depth, using: &generator)
        while term.description.count > Limits.standard.formulaLength {
            term = Self.term(depth: depth, using: &generator)
        }
        return term
    }

    /// The standard limits with the budget each check sets.
    static func limits(steps: Int) -> Limits {
        var limits = Limits.standard
        limits.formulaSteps = steps
        return limits
    }

    static func evaluate(_ term: Term, steps: Int) -> Result<Value, LanguageError> {
        Result { () throws(LanguageError) in
            let limits = limits(steps: steps)
            return try FormulaEvaluator(limits: limits).evaluate(
                Formula(parsing: term.description, limits: limits),
                in: EvaluationScope()
            )
        }
    }

    @Test(arguments: (0..<8).map(UInt64.init))
    func theEvaluatorAgreesWithTheReferenceAndStaysInItsBudget(seed: UInt64) {
        var generator = SplitMix(state: seed)
        for _ in 0..<250 {
            let term = Self.fittingTerm(depth: 5, using: &generator)
            let expected: Result<Value, LanguageError> = switch term.reference {
            case .success(let value): .success(.integer(value))
            case .failure(let failure): .failure(.formulaUnavailable(failure))
            }
            let outcome = Self.evaluate(term, steps: term.nodes)
            #expect(outcome == expected, "\(term)")
            #expect(Self.evaluate(term, steps: term.nodes) == outcome, "\(term)")
            if case .success = Self.evaluate(term, steps: term.nodes - 1) {
                Issue.record("\(term) gave a value with one step fewer than its \(term.nodes) nodes")
            }
        }
    }

    /// An evaluation says the steps it took: one a node for a formula with a value, no more for one that fails on the
    /// way, and the value `evaluate` gives.
    @Test(arguments: (0..<4).map(UInt64.init))
    func anEvaluationSaysItTookOneStepANode(seed: UInt64) throws {
        var generator = SplitMix(state: seed)
        for _ in 0..<250 {
            let term = Self.fittingTerm(depth: 5, using: &generator)
            let formula = try Formula(parsing: term.description)
            let evaluation = FormulaEvaluator().evaluation(of: formula, in: EvaluationScope())
            switch term.reference {
            case .success: #expect(evaluation.steps == term.nodes, "\(term)")
            case .failure: #expect(evaluation.steps <= term.nodes, "\(term)")
            }
            #expect(evaluation.value == Self.evaluate(term, steps: Limits.standard.formulaSteps), "\(term)")
        }
    }
}
