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

    /// One evaluation: its value, or why it has none, and the steps it took.
    package struct Evaluation: Sendable {
        /// The value, or ``LanguageError/formulaUnavailable(_:)`` with the reason there's none.
        package let value: Result<Value, LanguageError>
        /// The steps it took from the budget: the whole budget when it ran out.
        package let steps: Int
    }

    /// The value of `formula` in `scope`.
    ///
    /// - Throws: ``LanguageError/formulaUnavailable(_:)`` with the reason the formula has no value.
    public func evaluate(_ formula: Formula, in scope: EvaluationScope) throws(LanguageError) -> Value {
        switch evaluation(of: formula, in: scope).value {
        case .success(let value): value
        case .failure(let error): throw error
        }
    }

    /// The value of `formula` in `scope`, or why it has none, with the steps it took: what a renderer counts when the
    /// work drawing takes is measured.
    package func evaluation(of formula: Formula, in scope: EvaluationScope) -> Evaluation {
        var run = FormulaEvaluation(scope: scope, budget: limits.formulaSteps)
        let value: Result<Value, LanguageError>
        do {
            value = .success(try run.value(of: formula.syntax))
        } catch {
            value = .failure(.formulaUnavailable(error))
        }
        return Evaluation(value: value, steps: limits.formulaSteps - run.budget)
    }

    /// Whether `formula` is true in `scope`; false when it has no value or isn't a Boolean, as an `if` counts it.
    public func isTrue(_ formula: Formula, in scope: EvaluationScope) -> Bool {
        (try? evaluate(formula, in: scope)) == .bool(true)
    }
}

/// One evaluation: the scope, the names predicates bind, and the steps left.
struct FormulaEvaluation {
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
        try charge(1)
    }

    /// Takes `steps` from the budget, for work beyond one syntax node: an element a function visits or copies, or a
    /// run of text it walks.
    mutating func charge(_ steps: Int) throws(Failure) {
        guard steps <= budget else {
            budget = 0
            throw .budgetExhausted
        }
        budget -= steps
    }

    /// Takes a step for every `textStep` Unicode scalars of `text` a function walks, at least one.
    mutating func charge(walking text: String) throws(Failure) {
        try charge(Self.steps(walking: text))
    }

    /// Takes the steps of walking `text` once for every run of `other` it's compared with: a search's cost, which
    /// may compare the query at every place in the text.
    mutating func charge(walking text: String, timesWalking other: String) throws(Failure) {
        let (steps, overflow) = Self.steps(walking: text).multipliedReportingOverflow(by: Self.steps(walking: other))
        try charge(overflow ? Int.max : steps)
    }

    /// The steps a walk of `text` costs: one for every `textStep` Unicode scalars, at least one.
    static func steps(walking text: String) -> Int {
        1 + text.unicodeScalars.count / textStep
    }

    /// The Unicode scalars of text a function walks for one step.
    static let textStep = 64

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
        case .equal: return .bool(try isEqual(left, right))
        case .notEqual: return .bool(!(try isEqual(left, right)))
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

    /// Whether two values are equal: numbers by value whatever their kind, money in one currency, text by its
    /// scalars, and lists and records element by element and field by field, each a step, so a deep comparison is
    /// paid for as it goes.
    mutating func isEqual(_ lhs: Value, _ rhs: Value) throws(Failure) -> Bool {
        switch (lhs, rhs) {
        case (.list(let left), .list(let right)):
            guard left.count == right.count else { return false }
            for (leftElement, rightElement) in zip(left, right) {
                try step()
                guard try isEqual(leftElement, rightElement) else { return false }
            }
            return true
        case (.record(let left), .record(let right)):
            guard left.count == right.count else { return false }
            for (name, leftField) in left {
                try step()
                guard let rightField = right[name], try isEqual(leftField, rightField) else { return false }
            }
            return true
        case (.string(let left), .string(let right)):
            try charge(walking: left.utf8.count <= right.utf8.count ? left : right)
            return left == right
        case (.money(_, let left), .money(_, let right)) where left != right:
            return false
        default:
            if let pair = Numbers(lhs, rhs) { return pair.compare() == .orderedSame }
            return lhs == rhs
        }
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
