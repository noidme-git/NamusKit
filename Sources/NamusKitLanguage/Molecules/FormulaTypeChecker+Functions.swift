extension FormulaTypeChecker {
    // MARK: Functions

    func call(
        _ function: FormulaFunction,
        _ arguments: [FormulaSyntax],
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        func mismatch(_ message: String) -> FormulaTypeError { FormulaTypeError(code: .typeMismatch, message: message) }
        let first = try type(of: arguments[0], in: context, elements: &elements)
        var isSensitive = first.isSensitive

        // The functions whose second argument is evaluated once per element, with `it` bound to it.
        if function.isPerElement(argument: 1) || [.contains, .first, .last, .take].contains(function) {
            let element = try listElement(first, describing: arguments[0])
            var second: TypedValue?
            if arguments.count == 2 {
                if function.isPerElement(argument: 1) {
                    elements.append(element)
                    defer { elements.removeLast() }
                    second = try type(of: arguments[1], in: context, elements: &elements)
                } else {
                    second = try type(of: arguments[1], in: context, elements: &elements)
                }
                isSensitive = isSensitive || second?.isSensitive == true
            }
            // Sensitivity follows values, not the choices that pick them: the elements `filter`, `take`, `first` and
            // `last` give are the list's own, as sensitive as the list, whatever chose them. A count or a test
            // computed from a sensitive predicate is a new value, and sensitive.
            switch function {
            case .count, .any, .all, .filter:
                if let second { try expect(second, .bool, "\(function.rawValue)'s predicate") }
                if function == .filter { return TypedValue(first.type.unwrapped, isSensitive: first.isSensitive) }
                return TypedValue(function == .count ? .integer : .bool, isSensitive: isSensitive)
            case .sum:
                guard let term = second, term.type.isNumeric || term.type == .money || term.type == .any else {
                    throw mismatch("sum adds numbers or amounts of money, one for each element.")
                }
                return TypedValue(table.concrete(term.type), isSensitive: isSensitive)
            case .contains:
                guard let needle = second, table.unify(element.type, needle.type) != nil else {
                    throw mismatch("contains looks for a value of the list's element type, \(element.type).")
                }
                return TypedValue(.bool, isSensitive: isSensitive)
            case .first, .last:
                return TypedValue(.optional(element.type), isSensitive: first.isSensitive)
            default:
                guard let count = second else { throw mismatch("take needs a count.") }
                try expect(count, .integer, "take's count")
                return TypedValue(first.type.unwrapped, isSensitive: first.isSensitive)
            }
        }

        var rest: [TypedValue] = []
        for argument in arguments.dropFirst() {
            let value = try type(of: argument, in: context, elements: &elements)
            rest.append(value)
            isSensitive = isSensitive || value.isSensitive
        }
        switch function {
        case .isEmpty:
            switch first.type.unwrapped {
            case .list, .string, .id, .stringLiteral, .any, .null: return TypedValue(.bool, isSensitive: isSensitive)
            default: throw mismatch("isEmpty takes a list, text, or a value that may be missing.")
            }
        case .min, .max, .clamp:
            var shared = first.type
            for value in rest {
                guard let next = table.unify(shared, value.type) else {
                    throw mismatch(
                        "\(function.rawValue) compares values of one type; found \(shared) and \(value.type)."
                    )
                }
                shared = next
            }
            guard isOrdered(shared) else {
                throw mismatch("\(function.rawValue) compares numbers, dates, durations or amounts of money.")
            }
            return TypedValue(shared, isSensitive: isSensitive)
        case .abs, .round, .floor, .ceil:
            guard first.type.isNumeric || first.type == .any else {
                throw mismatch("\(function.rawValue) takes a number, not \(first.type).")
            }
            return TypedValue(first.type, isSensitive: isSensitive)
        case .length, .isBlank:
            try expectText(first, function)
            return TypedValue(function == .length ? .integer : .bool, isSensitive: isSensitive)
        case .search, .startsWith:
            try expectText(first, function)
            try expectText(rest[0], function)
            return TypedValue(.bool, isSensitive: isSensitive)
        case .money:
            try expect(first, .decimal, "money's amount")
            guard rest[0].type.isText || rest[0].type == .any else {
                throw mismatch("money's currency is text, such as 'EUR'.")
            }
            return TypedValue(.money, isSensitive: isSensitive)
        case .ratio:
            // A part of a whole: two numbers, or two amounts of money, whose currencies are checked when it runs.
            let isMoney = first.type == .money || rest[0].type == .money
            if isMoney {
                try expect(first, .money, "ratio's part")
                try expect(rest[0], .money, "ratio's whole")
            } else {
                guard first.type.isNumeric || first.type == .any, rest[0].type.isNumeric || rest[0].type == .any else {
                    throw mismatch("ratio divides a number by a number, or money by money in one currency.")
                }
            }
            return TypedValue(.optional(.number), isSensitive: isSensitive)
        case .date:
            try expectText(first, function)
            return TypedValue(.date, isSensitive: isSensitive)
        case .isBefore:
            try expect(first, .date, "isBefore")
            try expect(rest[0], .date, "isBefore")
            return TypedValue(.bool, isSensitive: isSensitive)
        default:
            throw mismatch("\(function.rawValue) can't be used this way.")
        }
    }

    func expectText(_ value: TypedValue, _ function: FormulaFunction) throws(FormulaTypeError) {
        guard value.type.isText || value.type == .any else {
            if value.type.isOptional && value.type.unwrapped.isText {
                throw FormulaTypeError(
                    code: .optionalNotProven,
                    message:
                        "\(function.rawValue) takes text, and this may be missing. Check it with '!= null &&' first."
                )
            }
            throw FormulaTypeError(code: .typeMismatch, message: "\(function.rawValue) takes text, not \(value.type).")
        }
    }
}
