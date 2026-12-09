import Foundation

/// Computes formulas' values from a scope.
///
/// Evaluation is pure: it reads the scope and nothing else, changes nothing, and always ends. Every failure fails
/// closed, as ``LanguageError/FormulaFailure`` says: a value missing from the scope, a division by zero, an index out
/// of range, prices in two currencies, bad text for `date`, overflow, or a used-up step budget. Nothing throws past
/// the caller and nothing shows raw error text.
///
/// Numbers mix by one rule: an integer meets a decimal as a decimal and a number as a number, and a decimal meets a
/// number as a number. A number literal such as `0.5` is read as an exact decimal, so money stays exact, and becomes
/// a number when it meets one. Integer division rounds toward zero.
///
/// Text never grows: there's no concatenation and no conversion of a number to text, so a formula can't build a
/// sentence. Sentences are words with arguments. `search` compares as `localizedStandardContains` does, ignoring case,
/// diacritics and width, but the same way on every device.
public struct FormulaEvaluator: Sendable {
    /// The limits evaluation is held to: the step budget.
    public let limits: Limits

    /// An evaluator held to `limits`.
    public init(limits: Limits = .standard) {
        self.limits = limits
    }

    /// The value of `formula` in `scope`.
    ///
    /// - Throws: ``LanguageError/formulaUnavailable(_:)`` with the reason the formula has no value.
    public func evaluate(_ formula: Formula, in scope: EvaluationScope) throws(LanguageError) -> Value {
        var run = Run(scope: scope, budget: limits.formulaSteps)
        do {
            return try run.value(of: formula.syntax)
        } catch {
            throw .formulaUnavailable(error)
        }
    }

    /// Whether `formula` is true in `scope`; false when it has no value or isn't a Boolean, as an `if` counts it.
    public func isTrue(_ formula: Formula, in scope: EvaluationScope) -> Bool {
        (try? evaluate(formula, in: scope)) == .bool(true)
    }
}

/// One evaluation: the scope, the names predicates bind, and the steps left.
private struct Run {
    typealias Failure = LanguageError.FormulaFailure

    let scope: EvaluationScope
    var budget: Int
    /// The element each enclosing predicate binds to `it`, innermost last.
    var elements: [Value] = []

    init(scope: EvaluationScope, budget: Int) {
        self.scope = scope
        self.budget = budget
    }

    mutating func step() throws(Failure) {
        budget -= 1
        guard budget >= 0 else { throw .budgetExhausted }
    }

    mutating func value(of syntax: FormulaSyntax) throws(Failure) -> Value {
        try step()
        switch syntax {
        case .null: return .null
        case .bool(let value): return .bool(value)
        case .integer(let value): return .integer(value)
        case .number(let text):
            guard let decimal = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
                throw .invalidArgument
            }
            return .decimal(decimal)
        case .string(let text): return .string(text)
        case .name(let name):
            if name == "it" {
                guard let element = elements.last else { throw .missingValue }
                return element
            }
            guard let value = scope.value(ofRoot: name) else { throw .missingValue }
            return value
        case .member(let base, let member):
            return try Self.member(member, of: try value(of: base))
        case .index(let base, let index):
            guard case .list(let elements) = try value(of: base) else { throw .typeMismatch }
            guard case .integer(let position) = try value(of: index) else { throw .typeMismatch }
            guard elements.indices.contains(position) else { throw .indexOutOfRange }
            return elements[position]
        case .unary(.not, let operand):
            return .bool(!(try boolean(operand)))
        case .unary(.negate, let operand):
            switch try value(of: operand) {
            case .integer(let value):
                let (result, overflow) = Int.zero.subtractingReportingOverflow(value)
                guard !overflow else { throw .overflow }
                return .integer(result)
            case .number(let value): return .number(-value)
            case .decimal(let value): return .decimal(-value)
            case .duration(let value): return .duration(.zero - value)
            default: throw .typeMismatch
            }
        case .binary(let op, let lhs, let rhs):
            return try binary(op, lhs, rhs)
        case .conditional(let condition, let then, let otherwise):
            return try boolean(condition) ? try value(of: then) : try value(of: otherwise)
        case .call(let function, let arguments):
            return try call(function, arguments)
        }
    }

    mutating func boolean(_ syntax: FormulaSyntax) throws(Failure) -> Bool {
        guard case .bool(let value) = try value(of: syntax) else { throw .typeMismatch }
        return value
    }

    static func member(_ name: String, of base: Value) throws(Failure) -> Value {
        switch base {
        case .record(let fields):
            guard let field = fields[name] else { throw .missingValue }
            return field
        case .price(let amount, let currency):
            switch name {
            case "amount": return .decimal(amount)
            case "currency": return .string(currency)
            default: throw .missingValue
            }
        default:
            throw .missingValue
        }
    }

    // MARK: Operators

    mutating func binary(
        _ op: FormulaSyntax.BinaryOperator,
        _ lhs: FormulaSyntax,
        _ rhs: FormulaSyntax
    ) throws(Failure) -> Value {
        switch op {
        case .and:
            guard try boolean(lhs) else { return .bool(false) }
            return .bool(try boolean(rhs))
        case .or:
            if try boolean(lhs) { return .bool(true) }
            return .bool(try boolean(rhs))
        case .coalesce:
            let left = try value(of: lhs)
            return left == .null ? try value(of: rhs) : left
        default: break
        }
        let left = try value(of: lhs)
        let right = try value(of: rhs)
        switch op {
        case .equal: return .bool(try Self.isEqual(left, right))
        case .notEqual: return .bool(!(try Self.isEqual(left, right)))
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            let order = try Self.compare(left, right)
            let holds = switch op {
            case .less: order == .orderedAscending
            case .lessOrEqual: order != .orderedDescending
            case .greater: order == .orderedDescending
            default: order != .orderedAscending
            }
            return .bool(holds)
        default: return try Self.arithmetic(op, left, right)
        }
    }

    static func isEqual(_ lhs: Value, _ rhs: Value) throws(Failure) -> Bool {
        if case .price(_, let left) = lhs, case .price(_, let right) = rhs, left != right { return false }
        if let pair = Numbers(lhs, rhs) { return pair.compare() == .orderedSame }
        return lhs == rhs
    }

    static func compare(_ lhs: Value, _ rhs: Value) throws(Failure) -> ComparisonResult {
        if let pair = Numbers(lhs, rhs) { return pair.compare() }
        switch (lhs, rhs) {
        case (.date(let left), .date(let right)): return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case (.duration(let left), .duration(let right)): return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case (.price(let left, let leftCurrency), .price(let right, let rightCurrency)):
            guard leftCurrency == rightCurrency else { throw .currencyMismatch }
            return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        default: throw .typeMismatch
        }
    }

    static func arithmetic(_ op: FormulaSyntax.BinaryOperator, _ lhs: Value, _ rhs: Value) throws(Failure) -> Value {
        switch (lhs, rhs) {
        case (.price(let left, let leftCurrency), .price(let right, let rightCurrency)):
            guard leftCurrency == rightCurrency else { throw .currencyMismatch }
            switch op {
            case .add: return .price(amount: left + right, currencyCode: leftCurrency)
            case .subtract: return .price(amount: left - right, currencyCode: leftCurrency)
            default: throw .typeMismatch
            }
        case (.price(let amount, let currency), .integer(let factor)), (.integer(let factor), .price(let amount, let currency)):
            guard op == .multiply else { throw .typeMismatch }
            return .price(amount: amount * Decimal(factor), currencyCode: currency)
        case (.date(let date), .duration(let duration)):
            switch op {
            case .add: return .date(date.addingTimeInterval(duration.seconds))
            case .subtract: return .date(date.addingTimeInterval(-duration.seconds))
            default: throw .typeMismatch
            }
        case (.duration(let left), .duration(let right)):
            switch op {
            case .add: return .duration(left + right)
            case .subtract: return .duration(left - right)
            default: throw .typeMismatch
            }
        default:
            guard let pair = Numbers(lhs, rhs) else { throw .typeMismatch }
            return try pair.apply(op)
        }
    }

    // MARK: Functions

    mutating func call(_ function: FormulaFunction, _ arguments: [FormulaSyntax]) throws(Failure) -> Value {
        switch function {
        case .count:
            let elements = try list(arguments[0])
            guard arguments.count == 2 else { return .integer(elements.count) }
            var count = 0
            for element in elements where try predicate(arguments[1], element) { count += 1 }
            return .integer(count)
        case .isEmpty:
            switch try value(of: arguments[0]) {
            case .null: return .bool(true)
            case .list(let elements): return .bool(elements.isEmpty)
            case .string(let text): return .bool(text.isEmpty)
            default: throw .typeMismatch
            }
        case .contains:
            let elements = try list(arguments[0])
            let needle = try value(of: arguments[1])
            for element in elements where try Self.isEqual(element, needle) { return .bool(true) }
            return .bool(false)
        case .first: return try list(arguments[0]).first ?? .null
        case .last: return try list(arguments[0]).last ?? .null
        case .take:
            let elements = try list(arguments[0])
            guard case .integer(let count) = try value(of: arguments[1]) else { throw .typeMismatch }
            return .list(Array(elements.prefix(max(0, count))))
        case .filter:
            var kept: [Value] = []
            for element in try list(arguments[0]) where try predicate(arguments[1], element) { kept.append(element) }
            return .list(kept)
        case .any:
            for element in try list(arguments[0]) where try predicate(arguments[1], element) { return .bool(true) }
            return .bool(false)
        case .all:
            for element in try list(arguments[0]) where !(try predicate(arguments[1], element)) { return .bool(false) }
            return .bool(true)
        case .sum:
            var total: Value?
            for element in try list(arguments[0]) {
                elements.append(element)
                defer { elements.removeLast() }
                let term = try value(of: arguments[1])
                if let sum = total {
                    total = try Self.arithmetic(.add, sum, term)
                } else {
                    total = term
                }
            }
            return total ?? .integer(0)
        case .min, .max:
            let left = try value(of: arguments[0])
            let right = try value(of: arguments[1])
            let order = try Self.compare(left, right)
            return (order == .orderedDescending) == (function == .min) ? right : left
        case .clamp:
            let target = try value(of: arguments[0])
            let low = try value(of: arguments[1])
            let high = try value(of: arguments[2])
            if try Self.compare(target, low) == .orderedAscending { return low }
            if try Self.compare(target, high) == .orderedDescending { return high }
            return target
        case .abs:
            switch try value(of: arguments[0]) {
            case .integer(let value):
                guard value != .min else { throw .overflow }
                return .integer(Swift.abs(value))
            case .number(let value): return .number(Swift.abs(value))
            case .decimal(let value): return .decimal(value < 0 ? -value : value)
            default: throw .typeMismatch
            }
        case .round, .floor, .ceil:
            let rule: FloatingPointRoundingRule = switch function {
            case .floor: .down
            case .ceil: .up
            default: .toNearestOrAwayFromZero
            }
            switch try value(of: arguments[0]) {
            case .integer(let value): return .integer(value)
            case .number(let value): return .number(value.rounded(rule))
            case .decimal(let value):
                var source = value
                var result = Decimal()
                let mode: NSDecimalNumber.RoundingMode = switch function {
                case .floor: .down
                case .ceil: .up
                default: .plain
                }
                NSDecimalRound(&result, &source, 0, mode)
                return .decimal(result)
            default: throw .typeMismatch
            }
        case .length:
            return .integer(try text(arguments[0]).count)
        case .isBlank:
            return .bool(try text(arguments[0]).allSatisfy(\.isWhitespace))
        case .search:
            let haystack = try text(arguments[0])
            let query = try text(arguments[1])
            guard !query.isEmpty else { return .bool(true) }
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
            return .bool(haystack.range(of: query, options: options) != nil)
        case .startsWith:
            return .bool(try text(arguments[0]).hasPrefix(try text(arguments[1])))
        case .price:
            let amount: Decimal = switch try value(of: arguments[0]) {
            case .integer(let value): Decimal(value)
            case .decimal(let value): value
            default: throw .typeMismatch
            }
            let currency = try text(arguments[1])
            guard currency.utf8.count == 3, currency.utf8.allSatisfy(ASCII.isUppercase) else { throw .invalidArgument }
            return .price(amount: amount, currencyCode: currency)
        case .discount:
            guard case .price(let amount, let currency) = try value(of: arguments[0]),
                  case .price(let original, let originalCurrency) = try value(of: arguments[1]) else {
                throw .typeMismatch
            }
            guard currency == originalCurrency else { throw .currencyMismatch }
            guard original > 0, amount < original, amount >= 0 else { return .null }
            let fraction = (original - amount) / original
            return .number(NSDecimalNumber(decimal: fraction).doubleValue)
        case .date:
            let text = try text(arguments[0])
            guard let date = Self.date(from: text) else { throw .invalidArgument }
            return .date(date)
        case .isBefore:
            guard case .date(let first) = try value(of: arguments[0]),
                  case .date(let second) = try value(of: arguments[1]) else { throw .typeMismatch }
            return .bool(first < second)
        }
    }

    mutating func list(_ syntax: FormulaSyntax) throws(Failure) -> [Value] {
        guard case .list(let elements) = try value(of: syntax) else { throw .typeMismatch }
        return elements
    }

    mutating func text(_ syntax: FormulaSyntax) throws(Failure) -> String {
        guard case .string(let text) = try value(of: syntax) else { throw .typeMismatch }
        return text
    }

    mutating func predicate(_ syntax: FormulaSyntax, _ element: Value) throws(Failure) -> Bool {
        elements.append(element)
        defer { elements.removeLast() }
        return try boolean(syntax)
    }

    /// The moment RFC 3339 text names, with an offset and optional fractional seconds; nil for other text.
    static func date(from text: String) -> Date? {
        if let date = try? Date(text, strategy: .iso8601) { return date }
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return try? fractional.parse(text)
    }
}

/// Two numbers, promoted to one kind: integers meet decimals as decimals and numbers as numbers, decimals meet
/// numbers as numbers.
private enum Numbers {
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
        case (.decimal(let left), .number(let right)): self = .numbers(NSDecimalNumber(decimal: left).doubleValue, right)
        case (.number(let left), .decimal(let right)): self = .numbers(left, NSDecimalNumber(decimal: right).doubleValue)
        default: return nil
        }
    }

    func compare() -> ComparisonResult {
        switch self {
        case .integers(let left, let right): left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case .decimals(let left, let right): left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case .numbers(let left, let right): left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        }
    }

    func apply(_ op: FormulaSyntax.BinaryOperator) throws(LanguageError.FormulaFailure) -> Value {
        switch self {
        case .integers(let left, let right):
            let (result, overflow): (Int, Bool)
            switch op {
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
            switch op {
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
            switch op {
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
