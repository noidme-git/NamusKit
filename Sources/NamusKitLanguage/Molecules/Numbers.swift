import Foundation

/// Two numbers, promoted to one kind: integers meet decimals as decimals and numbers as numbers, decimals meet
/// numbers as numbers.
enum Numbers {
    case integers(Int, Int)
    case decimals(Decimal, Decimal)
    case numbers(Double, Double)

    init?(_ lhs: Value, _ rhs: Value) {
        switch (lhs, rhs) {
        case (.integer(let left), .integer(let right)): self = .integers(left, right)
        case (.decimal(let left), .decimal(let right)): self = .decimals(left, right)
        case (.integer(let left), .decimal(let right)): self = .decimals(Decimal(left), right)
        case (.decimal(let left), .integer(let right)): self = .decimals(left, Decimal(right))
        case (.number(let left), .number(let right)): self = .numbers(left, right)
        case (.integer(let left), .number(let right)): self = .numbers(Double(left), right)
        case (.number(let left), .integer(let right)): self = .numbers(left, Double(right))
        case (.decimal(let left), .number(let right)):
            self = .numbers(NSDecimalNumber(decimal: left).doubleValue, right)
        case (.number(let left), .decimal(let right)):
            self = .numbers(left, NSDecimalNumber(decimal: right).doubleValue)
        default: return nil
        }
    }

    func compare() -> ComparisonResult {
        switch self {
        case .integers(let left, let right):
            left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case .decimals(let left, let right):
            left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case .numbers(let left, let right):
            left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        }
    }

    /// The result of `operation` on the two numbers, in their shared kind.
    func apply(_ operation: FormulaSyntax.BinaryOperator) throws(LanguageError.FormulaFailure) -> Value {
        switch self {
        case .integers(let left, let right): .integer(try Self.integer(left, operation, right))
        case .decimals(let left, let right): .decimal(try Self.decimal(left, operation, right))
        case .numbers(let left, let right): .number(try Self.number(left, operation, right))
        }
    }

    private static func integer(
        _ left: Int,
        _ operation: FormulaSyntax.BinaryOperator,
        _ right: Int
    ) throws(LanguageError.FormulaFailure) -> Int {
        let (result, overflow): (Int, Bool)
        switch operation {
        case .add: (result, overflow) = left.addingReportingOverflow(right)
        case .subtract: (result, overflow) = left.subtractingReportingOverflow(right)
        case .multiply: (result, overflow) = left.multipliedReportingOverflow(by: right)
        case .divide:
            guard right != 0 else { throw .divisionByZero }
            (result, overflow) = left.dividedReportingOverflow(by: right)
        case .remainder:
            guard right != 0 else { throw .divisionByZero }
            (result, overflow) = left.remainderReportingOverflow(dividingBy: right)
        default: throw .typeMismatch
        }
        guard !overflow else { throw .overflow }
        return result
    }

    private static func decimal(
        _ left: Decimal,
        _ operation: FormulaSyntax.BinaryOperator,
        _ right: Decimal
    ) throws(LanguageError.FormulaFailure) -> Decimal {
        switch operation {
        case .add: return try checked(left + right)
        case .subtract: return try checked(left - right)
        case .multiply: return try checked(left * right)
        case .divide:
            guard right != 0 else { throw .divisionByZero }
            return try checked(left / right)
        case .remainder:
            guard right != 0 else { throw .divisionByZero }
            // Truncated toward zero, as the integer remainder is.
            var quotient = left / right
            var truncated = Decimal()
            NSDecimalRound(&truncated, &quotient, 0, quotient < 0 ? .up : .down)
            return try checked(left - truncated * right)
        default: throw .typeMismatch
        }
    }

    private static func number(
        _ left: Double,
        _ operation: FormulaSyntax.BinaryOperator,
        _ right: Double
    ) throws(LanguageError.FormulaFailure) -> Double {
        let result: Double
        switch operation {
        case .add: result = left + right
        case .subtract: result = left - right
        case .multiply: result = left * right
        case .divide:
            guard right != 0 else { throw .divisionByZero }
            result = left / right
        case .remainder:
            guard right != 0 else { throw .divisionByZero }
            result = left.truncatingRemainder(dividingBy: right)
        default: throw .typeMismatch
        }
        guard result.isFinite else { throw .overflow }
        return result
    }
}

extension Numbers {
    /// `decimal`, or an overflow: Foundation's decimal arithmetic gives NaN where it runs out of digits, and NaN
    /// is never shown or compared.
    static func checked(_ decimal: Decimal) throws(LanguageError.FormulaFailure) -> Decimal {
        guard !decimal.isNaN else { throw .overflow }
        return decimal
    }

    /// An integer or a decimal as a decimal, or a finite double as one; nil for any other value.
    static func decimal(of value: Value) -> Decimal? {
        switch value {
        case .integer(let integer): Decimal(integer)
        case .decimal(let decimal): decimal
        case .number(let number) where number.isFinite: Decimal(number)
        default: nil
        }
    }
}

extension Duration {
    /// The duration in seconds, as a double.
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
