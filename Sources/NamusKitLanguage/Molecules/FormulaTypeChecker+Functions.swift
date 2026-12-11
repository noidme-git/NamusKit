extension FormulaTypeChecker {
    // MARK: Functions

    /// The values a function other than a list function is called with, typed.
    struct Operands {
        /// The first argument.
        let first: TypedValue
        /// The arguments after the first.
        let rest: [TypedValue]

        /// Whether any argument is sensitive, which makes the result sensitive.
        var isSensitive: Bool { first.isSensitive || rest.contains(where: \.isSensitive) }

        /// The result of the call, of `type`.
        func result(_ type: CheckedType) -> TypedValue { TypedValue(type, isSensitive: isSensitive) }
    }

    static func mismatch(_ message: String) -> FormulaTypeError {
        FormulaTypeError(code: .typeMismatch, message: message)
    }

    func call(
        _ function: FormulaFunction,
        _ arguments: [FormulaSyntax],
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        switch function {
        case .list(let function):
            return try call(function, arguments, in: context, elements: &elements)
        case .number(let function):
            let operands = try operands(of: arguments, in: context, elements: &elements)
            return operands.result(try type(of: function, operands))
        case .text(let function):
            let operands = try operands(of: arguments, in: context, elements: &elements)
            return operands.result(try type(of: function, operands))
        case .money(let function):
            let operands = try operands(of: arguments, in: context, elements: &elements)
            return operands.result(try type(of: function, operands))
        case .date(let function):
            let operands = try operands(of: arguments, in: context, elements: &elements)
            return operands.result(try type(of: function, operands))
        }
    }

    /// Every argument, typed in order.
    func operands(
        of arguments: [FormulaSyntax],
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> Operands {
        var typed: [TypedValue] = []
        for argument in arguments { typed.append(try type(of: argument, in: context, elements: &elements)) }
        return Operands(first: typed[0], rest: Array(typed.dropFirst()))
    }

    /// A list function's type. Sensitivity follows values, not the choices that pick them: the elements `filter`,
    /// `take`, `first` and `last` give are the list's own, as sensitive as the list, whatever chose them. A count or a
    /// test computed from a sensitive predicate is a new value, and sensitive.
    func call(
        _ function: FormulaFunction.ListFunction,
        _ arguments: [FormulaSyntax],
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        let first = try type(of: arguments[0], in: context, elements: &elements)
        guard function != .isEmpty else { return try emptiness(of: first) }
        let element = try listElement(first, describing: arguments[0])
        var second: TypedValue?
        if arguments.count == 2 {
            // The functions whose second argument is evaluated once per element, with `it` bound to it.
            if function.isPerElement { elements.append(element) }
            defer { if function.isPerElement { elements.removeLast() } }
            second = try type(of: arguments[1], in: context, elements: &elements)
        }
        let isSensitive = first.isSensitive || second?.isSensitive == true
        switch function {
        case .count, .any, .all, .filter:
            if let second { try expect(second, .bool, "\(function.rawValue)'s predicate") }
            if function == .filter { return TypedValue(first.type.unwrapped, isSensitive: first.isSensitive) }
            return TypedValue(function == .count ? .integer : .bool, isSensitive: isSensitive)
        case .sum:
            guard let term = second, term.type.isNumeric || term.type == .money || term.type == .any else {
                throw Self.mismatch("sum adds numbers or amounts of money, one for each element.")
            }
            return TypedValue(table.concrete(term.type), isSensitive: isSensitive)
        case .contains:
            guard let needle = second, table.unify(element.type, needle.type) != nil else {
                throw Self.mismatch("contains looks for a value of the list's element type, \(element.type).")
            }
            return TypedValue(.bool, isSensitive: isSensitive)
        case .first, .last:
            return TypedValue(.optional(element.type), isSensitive: first.isSensitive)
        case .take, .isEmpty:
            guard let count = second else { throw Self.mismatch("take needs a count.") }
            try expect(count, .integer, "take's count")
            return TypedValue(first.type.unwrapped, isSensitive: first.isSensitive)
        }
    }

    /// `isEmpty`'s type: it takes a list, text, or a value that may be missing.
    func emptiness(of value: TypedValue) throws(FormulaTypeError) -> TypedValue {
        switch value.type.unwrapped {
        case .list, .string, .id, .stringLiteral, .any, .null: TypedValue(.bool, isSensitive: value.isSensitive)
        default: throw Self.mismatch("isEmpty takes a list, text, or a value that may be missing.")
        }
    }

    func type(
        of function: FormulaFunction.NumberFunction,
        _ operands: Operands
    ) throws(FormulaTypeError) -> CheckedType {
        switch function {
        case .min, .max, .clamp:
            var shared = operands.first.type
            for value in operands.rest {
                guard let next = table.unify(shared, value.type) else {
                    throw Self.mismatch(
                        "\(function.rawValue) compares values of one type; found \(shared) and \(value.type)."
                    )
                }
                shared = next
            }
            guard isOrdered(shared) else {
                throw Self.mismatch("\(function.rawValue) compares numbers, dates, durations or amounts of money.")
            }
            return shared
        case .abs, .round, .floor, .ceil:
            guard operands.first.type.isNumeric || operands.first.type == .any else {
                throw Self.mismatch("\(function.rawValue) takes a number, not \(operands.first.type).")
            }
            return operands.first.type
        }
    }

    func type(of function: FormulaFunction.TextFunction, _ operands: Operands) throws(FormulaTypeError) -> CheckedType {
        for value in [operands.first] + operands.rest { try expectText(value, .text(function)) }
        return function == .length ? .integer : .bool
    }

    func type(
        of function: FormulaFunction.MoneyFunction,
        _ operands: Operands
    ) throws(FormulaTypeError) -> CheckedType {
        let (first, second) = (operands.first, operands.rest[0])
        switch function {
        case .money:
            try expect(first, .decimal, "money's amount")
            guard second.type.isText || second.type == .any else {
                throw Self.mismatch("money's currency is text, such as 'EUR'.")
            }
            return .money
        case .ratio:
            // A part of a whole: two numbers, or two amounts of money, whose currencies are checked when it runs.
            if first.type == .money || second.type == .money {
                try expect(first, .money, "ratio's part")
                try expect(second, .money, "ratio's whole")
            } else {
                guard first.type.isNumeric || first.type == .any, second.type.isNumeric || second.type == .any else {
                    throw Self.mismatch("ratio divides a number by a number, or money by money in one currency.")
                }
            }
            return .optional(.number)
        }
    }

    func type(of function: FormulaFunction.DateFunction, _ operands: Operands) throws(FormulaTypeError) -> CheckedType {
        switch function {
        case .date:
            try expectText(operands.first, .date(function))
            return .date
        case .isBefore:
            try expect(operands.first, .date, "isBefore")
            try expect(operands.rest[0], .date, "isBefore")
            return .bool
        }
    }

    func expectText(_ value: TypedValue, _ function: FormulaFunction) throws(FormulaTypeError) {
        guard value.type.isText || value.type == .any else {
            if value.type.isOptional && value.type.unwrapped.isText {
                throw FormulaTypeError(
                    code: .optionalNotProven,
                    message: "\(function.name) takes text, and this may be missing. Check it with '!= null &&' first."
                )
            }
            throw FormulaTypeError(code: .typeMismatch, message: "\(function.name) takes text, not \(value.type).")
        }
    }
}
