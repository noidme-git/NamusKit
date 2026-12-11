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

    func apply(_ operation: FormulaSyntax.BinaryOperator) throws(LanguageError.FormulaFailure) -> Value {
        switch self {
        case .integers(let left, let right):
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
            return .integer(result)
        case .decimals(let left, let right):
            switch operation {
            case .add: return .decimal(left + right)
            case .subtract: return .decimal(left - right)
            case .multiply: return .decimal(left * right)
            case .divide:
                guard right != 0 else { throw .divisionByZero }
                return .decimal(left / right)
            case .remainder:
                guard right != 0 else { throw .divisionByZero }
                var quotient = left / right
                var truncated = Decimal()
                NSDecimalRound(&truncated, &quotient, 0, .down)
                if quotient < 0 { NSDecimalRound(&truncated, &quotient, 0, .up) }
                return .decimal(left - truncated * right)
            default: throw .typeMismatch
            }
        case .numbers(let left, let right):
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
            return .number(result)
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
