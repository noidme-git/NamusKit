import Foundation

// MARK: Functions

extension FormulaEvaluation {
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
        // An array's first and last are read in place; nothing is walked or copied.
        case .first: return try list(arguments[0]).first ?? .null
        case .last: return try list(arguments[0]).last ?? .null
        case .take:
            let elements = try list(arguments[0])
            guard case .integer(let count) = try value(of: arguments[1]) else { throw .typeMismatch }
            let taken = elements.prefix(max(0, count))
            try charge(taken.count)
            return .list(Array(taken))
        case .contains:
            let elements = try list(arguments[0])
            let needle = try value(of: arguments[1])
            for element in elements {
                try step()
                if try isEqual(element, needle) { return .bool(true) }
            }
            return .bool(false)
        case .count, .filter, .any, .all:
            return try select(function, arguments)
        case .sum:
            return try sum(arguments)
        }
    }

    /// The sum of a term over a list's elements; for an empty list, the zero the formula gives, or the integer 0,
    /// which widens to a decimal or a number as arithmetic does.
    mutating func sum(_ arguments: [FormulaSyntax]) throws(Failure) -> Value {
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
        if let total { return total }
        return arguments.count == 3 ? try value(of: arguments[2]) : .integer(0)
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
            let walked = try text(arguments[0])
            try charge(walking: walked)
            return .integer(walked.count)
        case .isBlank:
            let walked = try text(arguments[0])
            try charge(walking: walked)
            return .bool(walked.allSatisfy(\.isWhitespace))
        case .search:
            let haystack = try text(arguments[0])
            let query = try text(arguments[1])
            // A search may compare the query at every place in the text, so it costs the walk of each times the other.
            try charge(walking: haystack, timesWalking: query)
            guard !query.isEmpty else { return .bool(true) }
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
            return .bool(haystack.range(of: query, options: options) != nil)
        case .startsWith:
            let whole = try text(arguments[0])
            let prefix = try text(arguments[1])
            try charge(walking: prefix)
            return .bool(whole.hasPrefix(prefix))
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
            let written = try text(arguments[0])
            try charge(walking: written)
            guard let date = DateText.date(from: written) else { throw .invalidArgument }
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
