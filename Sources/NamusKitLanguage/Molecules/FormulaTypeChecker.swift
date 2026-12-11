/// Why a formula doesn't type-check.
struct FormulaTypeError: Error, Hashable, Sendable {
    let code: Diagnostic.Code
    let message: String
}

/// Checks a formula's types against what it reads, with narrowing: an optional is used as a value only where it's
/// proven present, by an earlier `x != null &&` in the formula, the `if` of the node or a node above it, or for a
/// source's value, the `loaded` slot of its data phase or an `if` that checks the phase is `loaded`.
struct FormulaTypeChecker: Sendable {
    let table: TypeTable

    /// The formula's type in `context`.
    func check(_ formula: Formula, in context: FormulaContext) throws(FormulaTypeError) -> TypedValue {
        var elements: [TypedValue] = []
        return try type(of: formula.syntax, in: context, elements: &elements)
    }

    /// The paths a condition proves present when it's true.
    static func facts(of syntax: FormulaSyntax) -> Set<String> {
        switch syntax {
        case .binary(.logicalAnd, let lhs, let rhs):
            return facts(of: lhs).union(facts(of: rhs))
        case .binary(.notEqual, let lhs, .null):
            return lhs.path.map { [$0] } ?? []
        case .binary(.notEqual, .null, let rhs):
            return rhs.path.map { [$0] } ?? []
        case .binary(.equal, let lhs, .string("loaded")), .binary(.equal, .string("loaded"), let lhs):
            guard let path = lhs.path, path.hasPrefix("data."), path.hasSuffix(".phase") else { return [] }
            return [String(path.dropLast("phase".count)) + "value"]
        default:
            return []
        }
    }

    // MARK: Syntax

    /// The type of a formula's syntax, and whether its value is sensitive; `elements` holds the element a list
    /// function's predicate reads as `it`, innermost last.
    func type(
        of syntax: FormulaSyntax,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        switch syntax {
        case .null, .bool, .integer, .number, .string:
            return Self.literalType(of: syntax)
        case .name(let name):
            return try nameType(name, in: context, elements: elements)
        case .member(let base, let member):
            return try memberType(base, member, path: syntax.path, in: context, elements: &elements)
        case .index(let base, let index):
            return try indexType(base, index, in: context, elements: &elements)
        case .unary(let operation, let operand):
            return try unary(operation, operand, in: context, elements: &elements)
        case .binary(let operation, let lhs, let rhs):
            return try binary(operation, lhs, rhs, in: context, elements: &elements)
        case .conditional(let condition, let then, let otherwise):
            return try conditional(condition, then, otherwise, in: context, elements: &elements)
        case .call(let function, let arguments):
            return try call(function, arguments, in: context, elements: &elements)
        }
    }

    /// The type of a literal's syntax.
    private static func literalType(of syntax: FormulaSyntax) -> TypedValue {
        switch syntax {
        case .bool: TypedValue(.bool)
        case .integer: TypedValue(.integerLiteral)
        case .number: TypedValue(.numberLiteral)
        case .string(let text): TypedValue(.stringLiteral([text]))
        default: TypedValue(.null)
        }
    }

    /// A root by name, narrowed by the facts that hold, or `it`, the innermost element.
    private func nameType(
        _ name: String,
        in context: FormulaContext,
        elements: [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        if name == "it" {
            guard let element = elements.last else {
                throw FormulaTypeError(
                    code: .unknownName,
                    message: "'it' is the element inside a list function's predicate, and only there."
                )
            }
            return element
        }
        guard let root = context.roots[name] else {
            let names = context.roots.keys.sorted().joined(separator: ", ")
            throw FormulaTypeError(
                code: .unknownName,
                message: "'\(name)' isn't a name here. A formula here starts with one of: \(names)."
            )
        }
        return narrowed(root, path: name, in: context)
    }

    /// A member of a record that's proven present, narrowed by the facts that hold on its `path`.
    private func memberType(
        _ base: FormulaSyntax,
        _ member: String,
        path: String?,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        let baseValue = try type(of: base, in: context, elements: &elements)
        if baseValue.type == .any { return TypedValue(.any, isSensitive: baseValue.isSensitive) }
        if baseValue.type.isOptional {
            throw FormulaTypeError(
                code: .optionalNotProven,
                message:
                    """
                    '\(base.path ?? "the value")' may be missing. Check it with '!= null &&' first, or put the \
                    node inside an if that does.
                    """
            )
        }
        guard let fields = table.fields(of: baseValue.type) else {
            throw FormulaTypeError(
                code: .unknownName,
                message: "\(baseValue.type) has no members, so '.\(member)' can't be read."
            )
        }
        guard let field = fields[member] else {
            let known = fields.keys.sorted().joined(separator: ", ")
            throw FormulaTypeError(
                code: .unknownName,
                message: "'\(member)' isn't a member of \(baseValue.type). Its members are: \(known)."
            )
        }
        let value = TypedValue(field.type, isSensitive: baseValue.isSensitive || field.isSensitive)
        return path.map { narrowed(value, path: $0, in: context) } ?? value
    }

    /// An element of a list, at an integer index.
    private func indexType(
        _ base: FormulaSyntax,
        _ index: FormulaSyntax,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        let list = try type(of: base, in: context, elements: &elements)
        let position = try type(of: index, in: context, elements: &elements)
        guard table.isAssignable(position.type, to: .integer) else {
            throw FormulaTypeError(
                code: .typeMismatch,
                message: "A list's index is an integer, not \(position.type)."
            )
        }
        let element = try listElement(list, describing: base)
        return TypedValue(element.type, isSensitive: element.isSensitive || position.isSensitive)
    }

    /// `!` on a bool, or `-` on a number or a duration.
    private func unary(
        _ operation: FormulaSyntax.UnaryOperator,
        _ operand: FormulaSyntax,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        let value = try type(of: operand, in: context, elements: &elements)
        switch operation {
        case .not:
            try expect(value, .bool, "'!'")
            return TypedValue(.bool, isSensitive: value.isSensitive)
        case .negate:
            guard value.type.isNumeric || value.type == .duration || value.type == .any else {
                throw FormulaTypeError(
                    code: .typeMismatch,
                    message: "'-' negates a number or a duration, not \(value.type)."
                )
            }
            return value
        }
    }

    /// A conditional: a bool test, and two branches of one type, the first read with the test's facts.
    private func conditional(
        _ condition: FormulaSyntax,
        _ then: FormulaSyntax,
        _ otherwise: FormulaSyntax,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        let test = try type(of: condition, in: context, elements: &elements)
        try expect(test, .bool, "A conditional's test")
        let whenTrue = try type(of: then, in: context.adding(Self.facts(of: condition)), elements: &elements)
        let whenFalse = try type(of: otherwise, in: context, elements: &elements)
        guard let shared = table.unify(whenTrue.type, whenFalse.type) else {
            throw FormulaTypeError(
                code: .typeMismatch,
                message: "A conditional's branches have one type; these are \(whenTrue.type) and \(whenFalse.type)."
            )
        }
        return TypedValue(shared, isSensitive: test.isSensitive || whenTrue.isSensitive || whenFalse.isSensitive)
    }

    func narrowed(_ value: TypedValue, path: String, in context: FormulaContext) -> TypedValue {
        guard case .optional(let wrapped) = value.type, context.facts.contains(path) else { return value }
        return TypedValue(wrapped, isSensitive: value.isSensitive)
    }

    func listElement(
        _ list: TypedValue,
        describing syntax: FormulaSyntax
    ) throws(FormulaTypeError) -> TypedValue {
        switch list.type {
        case .list(let element): return TypedValue(element, isSensitive: list.isSensitive)
        case .any: return TypedValue(.any, isSensitive: list.isSensitive)
        case .optional(.list):
            throw FormulaTypeError(
                code: .optionalNotProven,
                message:
                    """
                    '\(syntax.path ?? "the list")' may be missing. Read it inside its data phase's loaded slot, or \
                    check it with '!= null &&'.
                    """
            )
        default:
            throw FormulaTypeError(code: .typeMismatch, message: "Expected a list, found \(list.type).")
        }
    }

    func expect(_ value: TypedValue, _ type: CheckedType, _ what: String) throws(FormulaTypeError) {
        guard table.isAssignable(value.type, to: type) else {
            if value.type.isOptional && table.isAssignable(value.type.unwrapped, to: type) {
                throw FormulaTypeError(
                    code: .optionalNotProven,
                    message: "\(what) takes \(type), and this may be missing. Check it with '!= null &&' first."
                )
            }
            throw FormulaTypeError(code: .typeMismatch, message: "\(what) takes \(type), not \(value.type).")
        }
    }
}

// MARK: Operators

extension FormulaTypeChecker {
    func binary(
        _ operation: FormulaSyntax.BinaryOperator,
        _ lhs: FormulaSyntax,
        _ rhs: FormulaSyntax,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        let left = try type(of: lhs, in: context, elements: &elements)
        let rightContext = operation == .logicalAnd ? context.adding(Self.facts(of: lhs)) : context
        let right = try type(of: rhs, in: rightContext, elements: &elements)
        let isSensitive = left.isSensitive || right.isSensitive
        func mismatch(_ message: String) -> FormulaTypeError { FormulaTypeError(code: .typeMismatch, message: message) }
        switch operation {
        case .logicalAnd, .logicalOr:
            try expect(left, .bool, "'\(operation.rawValue)'")
            try expect(right, .bool, "'\(operation.rawValue)'")
            return TypedValue(.bool, isSensitive: isSensitive)
        case .coalesce:
            guard left.type.isOptional || left.type == .any else {
                throw mismatch("'??' gives a value for one that may be missing; \(left.type) is never missing.")
            }
            let wrapped = left.type == .null ? CheckedType.any : left.type.unwrapped
            guard let shared = table.unify(wrapped, right.type) else {
                throw mismatch("'??' needs both sides of one type; these are \(wrapped) and \(right.type).")
            }
            return TypedValue(shared, isSensitive: isSensitive)
        case .equal, .notEqual:
            // Comparing with null asks whether a value is there, which any value that may be missing can answer.
            let asksPresence = (left.type == .null && (right.type.isOptional || right.type == .any))
                || (right.type == .null && (left.type.isOptional || left.type == .any))
            guard asksPresence || table.unify(left.type, right.type).map(isEquatable) == true else {
                throw mismatch(
                    "'\(operation.rawValue)' compares two values of one type; these are \(left.type) and \(right.type)."
                )
            }
            return TypedValue(.bool, isSensitive: isSensitive)
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            guard let shared = table.unify(left.type, right.type), isOrdered(shared) else {
                if left.type.isOptional || right.type.isOptional {
                    throw FormulaTypeError(
                        code: .optionalNotProven,
                        message:
                            """
                            '\(operation.rawValue)' compares values, and one may be missing. Check it with \
                            '!= null &&' first.
                            """
                    )
                }
                throw mismatch(
                    """
                    '\(operation.rawValue)' compares numbers, dates, durations or amounts of money of one type; \
                    these are \(left.type) and \(right.type).
                    """
                )
            }
            return TypedValue(.bool, isSensitive: isSensitive)
        case .add, .subtract, .multiply, .divide, .remainder:
            if left.type.isText || right.type.isText {
                throw mismatch(
                    """
                    Formulas don't build text. Put the values in words with arguments: {\"string\": \"key\", \
                    \"args\": [...]}.
                    """
                )
            }
            switch (left.type, right.type, operation) {
            case (.money, .money, .add), (.money, .money, .subtract):
                return TypedValue(.money, isSensitive: isSensitive)
            case (.money, .integer, .multiply), (.money, .integerLiteral, .multiply), (.integer, .money, .multiply),
                 (.integerLiteral, .money, .multiply):
                return TypedValue(.money, isSensitive: isSensitive)
            case (.date, .duration, .add), (.date, .duration, .subtract):
                return TypedValue(.date, isSensitive: isSensitive)
            case (.duration, .duration, .add), (.duration, .duration, .subtract):
                return TypedValue(.duration, isSensitive: isSensitive)
            default:
                guard let shared = table.unify(left.type, right.type), shared.isNumeric || shared == .any else {
                    if left.type.isOptional || right.type.isOptional {
                        throw FormulaTypeError(
                            code: .optionalNotProven,
                            message:
                                """
                                '\(operation.rawValue)' needs values, and one may be missing. Use '??' or check \
                                it with '!= null &&'.
                                """
                        )
                    }
                    throw mismatch(
                        """
                        '\(operation.rawValue)' works on numbers of one type; these are \(left.type) and \
                        \(right.type).
                        """
                    )
                }
                return TypedValue(shared, isSensitive: isSensitive)
            }
        }
    }

    func isEquatable(_ type: CheckedType) -> Bool {
        switch type {
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .integerLiteral, .numberLiteral,
             .stringLiteral, .enumeration, .null, .any: true
        case .optional(let wrapped): isEquatable(wrapped)
        default: false
        }
    }

    func isOrdered(_ type: CheckedType) -> Bool {
        switch type {
        case .integer, .number, .decimal, .integerLiteral, .numberLiteral, .date, .duration, .money, .any: true
        default: false
        }
    }
}
