import Foundation

/// Computes formulas' values from a scope.
///
/// Evaluation is pure: it reads the scope and nothing else, changes nothing, and always ends. Every failure fails
/// closed, as ``LanguageError/FormulaFailure`` says: a value missing from the scope, a division by zero, an index out
/// of range, money in two currencies, bad text for `date`, overflow, or a used-up step budget. Nothing throws past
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
            return try self.value(named: name)
        case .member(let base, let member):
            return try Self.member(member, of: try value(of: base))
        case .index(let base, let index):
            return try element(of: base, at: index)
        case .unary(.not, let operand):
            return .bool(!(try boolean(operand)))
        case .unary(.negate, let operand):
            return try Self.negated(try value(of: operand))
        case .binary(let operation, let lhs, let rhs):
            return try binary(operation, lhs, rhs)
        case .conditional(let condition, let then, let otherwise):
            return try boolean(condition) ? try value(of: then) : try value(of: otherwise)
        case .call(let function, let arguments):
            return try call(function, arguments)
        }
    }

    /// The element `it` names, or a root of the scope.
    func value(named name: String) throws(Failure) -> Value {
        if name == "it" {
            guard let element = elements.last else { throw .missingValue }
            return element
        }
        guard let value = scope.value(ofRoot: name) else { throw .missingValue }
        return value
    }

    mutating func element(of base: FormulaSyntax, at index: FormulaSyntax) throws(Failure) -> Value {
        guard case .list(let elements) = try value(of: base) else { throw .typeMismatch }
        guard case .integer(let position) = try value(of: index) else { throw .typeMismatch }
        guard elements.indices.contains(position) else { throw .indexOutOfRange }
        return elements[position]
    }

    static func negated(_ value: Value) throws(Failure) -> Value {
        switch value {
        case .integer(let value):
            let (result, overflow) = Int.zero.subtractingReportingOverflow(value)
            guard !overflow else { throw .overflow }
            return .integer(result)
        case .number(let value): return .number(-value)
        case .decimal(let value): return .decimal(-value)
        case .duration(let value): return .duration(.zero - value)
        default: throw .typeMismatch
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
        case .money(let amount, let currency):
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
        _ operation: FormulaSyntax.BinaryOperator,
        _ lhs: FormulaSyntax,
        _ rhs: FormulaSyntax
    ) throws(Failure) -> Value {
        switch operation {
        case .logicalAnd:
            guard try boolean(lhs) else { return .bool(false) }
            return .bool(try boolean(rhs))
        case .logicalOr:
            if try boolean(lhs) { return .bool(true) }
            return .bool(try boolean(rhs))
        case .coalesce:
            let left = try value(of: lhs)
            return left == .null ? try value(of: rhs) : left
        default: break
        }
        let left = try value(of: lhs)
        let right = try value(of: rhs)
        switch operation {
        case .equal: return .bool(try Self.isEqual(left, right))
        case .notEqual: return .bool(!(try Self.isEqual(left, right)))
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            let order = try Self.compare(left, right)
            let holds = switch operation {
            case .less: order == .orderedAscending
            case .lessOrEqual: order != .orderedDescending
            case .greater: order == .orderedDescending
            default: order != .orderedAscending
            }
            return .bool(holds)
        default: return try Self.arithmetic(operation, left, right)
        }
    }

    static func isEqual(_ lhs: Value, _ rhs: Value) throws(Failure) -> Bool {
        if case .money(_, let left) = lhs, case .money(_, let right) = rhs, left != right { return false }
        if let pair = Numbers(lhs, rhs) { return pair.compare() == .orderedSame }
        return lhs == rhs
    }

    /// `part` as a fraction of `whole`, both numbers or both money in one currency; null when the whole is zero.
    static func ratio(_ part: Value, of whole: Value) throws(Failure) -> Value {
        let (numerator, denominator): (Decimal, Decimal)
        switch (part, whole) {
        case (.money(let amount, let currency), .money(let total, let totalCurrency)):
            guard currency == totalCurrency else { throw .currencyMismatch }
            (numerator, denominator) = (amount, total)
        default:
            guard let left = Numbers.decimal(of: part), let right = Numbers.decimal(of: whole) else {
                throw .typeMismatch
            }
            (numerator, denominator) = (left, right)
        }
        guard !denominator.isZero else { return .null }
        let fraction = NSDecimalNumber(decimal: numerator / denominator).doubleValue
        guard fraction.isFinite else { throw .overflow }
        return .number(fraction)
    }

    static func compare(_ lhs: Value, _ rhs: Value) throws(Failure) -> ComparisonResult {
        if let pair = Numbers(lhs, rhs) { return pair.compare() }
        switch (lhs, rhs) {
        case (.date(let left), .date(let right)):
            return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case (.duration(let left), .duration(let right)):
            return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        case (.money(let left, let leftCurrency), .money(let right, let rightCurrency)):
            guard leftCurrency == rightCurrency else { throw .currencyMismatch }
            return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
        default: throw .typeMismatch
        }
    }

    static func arithmetic(
        _ operation: FormulaSyntax.BinaryOperator,
        _ lhs: Value,
        _ rhs: Value
    ) throws(Failure) -> Value {
        switch (lhs, rhs) {
        case (.money(let left, let leftCurrency), .money(let right, let rightCurrency)):
            guard leftCurrency == rightCurrency else { throw .currencyMismatch }
            switch operation {
            case .add: return .money(amount: try Numbers.checked(left + right), currencyCode: leftCurrency)
            case .subtract: return .money(amount: try Numbers.checked(left - right), currencyCode: leftCurrency)
            default: throw .typeMismatch
            }
        case (.money(let amount, let currency), .integer(let factor)),
            (.integer(let factor), .money(let amount, let currency)):
            guard operation == .multiply else { throw .typeMismatch }
            return .money(amount: try Numbers.checked(amount * Decimal(factor)), currencyCode: currency)
        case (.date(let date), .duration(let duration)):
            switch operation {
            case .add: return .date(date.addingTimeInterval(duration.seconds))
            case .subtract: return .date(date.addingTimeInterval(-duration.seconds))
            default: throw .typeMismatch
            }
        case (.duration(let left), .duration(let right)):
            switch operation {
            case .add: return .duration(left + right)
            case .subtract: return .duration(left - right)
            default: throw .typeMismatch
            }
        default:
            guard let pair = Numbers(lhs, rhs) else { throw .typeMismatch }
            return try pair.apply(operation)
        }
    }
}

// MARK: Functions

extension Run {
    mutating func call(_ function: FormulaFunction, _ arguments: [FormulaSyntax]) throws(Failure) -> Value {
        switch function {
        case .list(let function): try call(function, arguments)
        case .number(let function): try call(function, arguments)
        case .text(let function): try call(function, arguments)
        case .money(let function): try call(function, arguments)
        case .date(let function): try call(function, arguments)
        }
    }

    mutating func call(
        _ function: FormulaFunction.ListFunction,
        _ arguments: [FormulaSyntax]
    ) throws(Failure) -> Value {
        switch function {
        case .isEmpty:
            switch try value(of: arguments[0]) {
            case .null: return .bool(true)
            case .list(let elements): return .bool(elements.isEmpty)
            case .string(let text): return .bool(text.isEmpty)
            default: throw .typeMismatch
            }
        case .first: return try list(arguments[0]).first ?? .null
        case .last: return try list(arguments[0]).last ?? .null
        case .take:
            let elements = try list(arguments[0])
            guard case .integer(let count) = try value(of: arguments[1]) else { throw .typeMismatch }
            return .list(Array(elements.prefix(max(0, count))))
        case .contains:
            let elements = try list(arguments[0])
            let needle = try value(of: arguments[1])
            for element in elements where try Self.isEqual(element, needle) { return .bool(true) }
            return .bool(false)
        case .count, .filter, .any, .all:
            return try select(function, arguments)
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
        }
    }

    /// The functions that test each element of a list with a predicate.
    mutating func select(
        _ function: FormulaFunction.ListFunction,
        _ arguments: [FormulaSyntax]
    ) throws(Failure) -> Value {
        let elements = try list(arguments[0])
        guard arguments.count == 2 else { return .integer(elements.count) }
        var kept: [Value] = []
        for element in elements {
            let isKept = try predicate(arguments[1], element)
            // `any` and `all` stop at the first element that decides them.
            if function == .any && isKept { return .bool(true) }
            if function == .all && !isKept { return .bool(false) }
            if isKept { kept.append(element) }
        }
        return switch function {
        case .count: .integer(kept.count)
        case .any: .bool(false)
        case .all: .bool(true)
        default: .list(kept)
        }
    }

    mutating func call(
        _ function: FormulaFunction.NumberFunction,
        _ arguments: [FormulaSyntax]
    ) throws(Failure) -> Value {
        switch function {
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
            return try Self.rounded(try value(of: arguments[0]), function)
        }
    }

    /// `value` rounded to a whole number by `function`: `round` to the nearest, halves away from zero.
    static func rounded(_ value: Value, _ function: FormulaFunction.NumberFunction) throws(Failure) -> Value {
        switch value {
        case .integer: return value
        case .number(let number):
            let rule: FloatingPointRoundingRule = switch function {
            case .floor: .down
            case .ceil: .up
            default: .toNearestOrAwayFromZero
            }
            return .number(number.rounded(rule))
        case .decimal(let decimal):
            var source = decimal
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
    }

    mutating func call(
        _ function: FormulaFunction.TextFunction,
        _ arguments: [FormulaSyntax]
    ) throws(Failure) -> Value {
        switch function {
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
        }
    }

    mutating func call(
        _ function: FormulaFunction.MoneyFunction,
        _ arguments: [FormulaSyntax]
    ) throws(Failure) -> Value {
        switch function {
        case .money:
            let amount: Decimal = switch try value(of: arguments[0]) {
            case .integer(let value): Decimal(value)
            case .decimal(let value): value
            default: throw .typeMismatch
            }
            let currency = try text(arguments[1])
            guard currency.utf8.count == 3, currency.utf8.allSatisfy(ASCII.isUppercase) else { throw .invalidArgument }
            return .money(amount: amount, currencyCode: currency)
        case .ratio:
            return try Self.ratio(try value(of: arguments[0]), of: try value(of: arguments[1]))
        }
    }

    mutating func call(
        _ function: FormulaFunction.DateFunction,
        _ arguments: [FormulaSyntax]
    ) throws(Failure) -> Value {
        switch function {
        case .date:
            let text = try text(arguments[0])
            guard let date = DateText.date(from: text) else { throw .invalidArgument }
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
}
