/// A type as the formula checker sees it: the value types, plus the types of literals, which adapt to what they meet
/// as Swift's literals do, and `any` after an error, so one mistake isn't reported again by everything that uses it.
indirect enum CheckedType: Hashable, Sendable, CustomStringConvertible {
    case null
    case bool, integer, number, decimal, string, id, date, duration, price, image, stockStatus, ratingSummary, presence
    case integerLiteral
    case numberLiteral
    case stringLiteral(Set<String>)
    case enumeration(String)
    case record(String)
    case list(CheckedType)
    case optional(CheckedType)
    case any

    var description: String {
        switch self {
        case .null: "null"
        case .bool: "bool"
        case .integer: "integer"
        case .number: "number"
        case .decimal: "decimal"
        case .string: "string"
        case .id: "id"
        case .date: "date"
        case .duration: "duration"
        case .price: "price"
        case .image: "image"
        case .stockStatus: "stockStatus"
        case .ratingSummary: "ratingSummary"
        case .presence: "presence"
        case .integerLiteral: "an integer literal"
        case .numberLiteral: "a number literal"
        case .stringLiteral(let values): values.count == 1 ? "the string '\(values.first ?? "")'" : "a string literal"
        case .enumeration(let name): name.hasPrefix("#") ? String(name.dropFirst()) : name
        case .record(let name): name.hasPrefix("#") ? "a record" : name
        case .list(let element): "list<\(element)>"
        case .optional(let wrapped): "\(wrapped)?"
        case .any: "any"
        }
    }

    var unwrapped: CheckedType {
        if case .optional(let wrapped) = self { return wrapped.unwrapped }
        return self
    }

    var isOptional: Bool {
        switch self {
        case .optional, .null: true
        default: false
        }
    }

    var isNumeric: Bool {
        switch self {
        case .integer, .number, .decimal, .integerLiteral, .numberLiteral: true
        default: false
        }
    }

    var isText: Bool {
        switch self {
        case .string, .id, .stringLiteral: true
        default: false
        }
    }
}

/// A formula's type, and whether its value holds personal data. Sensitivity is carried through every operator and
/// function, so it never depends on what a value looks like.
struct TypedValue: Hashable, Sendable {
    var type: CheckedType
    var isSensitive: Bool

    init(_ type: CheckedType, isSensitive: Bool = false) {
        self.type = type
        self.isSensitive = isSensitive
    }
}

/// The records and enumerations formulas may meet, by name: those data files and providers declare, the built-in
/// ones, and the anonymous records of scopes, whose names begin with `#`.
struct TypeTable: Sendable {
    struct Field: Hashable, Sendable {
        var type: CheckedType
        var isSensitive: Bool
    }

    var records: [String: [String: Field]] = [:]
    var enumerations: [String: Set<String>] = [
        "deliveryStatus": Set(ValueType.deliveryStatuses),
        "#stockStatus": Set(ValueType.stockStatuses),
        "#phase": ["loading", "loaded", "empty", "failed"],
        "#errorKind": ["refused", "cancelled", "failed", "offline", "permissionDenied"],
        "#layoutDirection": ["leftToRight", "rightToLeft"],
        "#colorScheme": ["light", "dark"],
        "#sizeClass": ["compact", "regular"]
    ]

    /// The checker's type for a declared type. A name that's neither a record nor an enumeration is `any`; the
    /// validator reports it where it's declared.
    func checked(_ type: ValueType) -> CheckedType {
        switch type {
        case .bool: .bool
        case .integer: .integer
        case .number: .number
        case .decimal: .decimal
        case .string, .text: .string
        case .id: .id
        case .date: .date
        case .duration: .duration
        case .price: .price
        case .image: .image
        case .stockStatus: .stockStatus
        case .deliveryStatus: .enumeration("deliveryStatus")
        case .ratingSummary: .ratingSummary
        case .presence: .presence
        case .named(let name):
            if records[name] != nil {
                .record(name)
            } else if enumerations[name] != nil {
                .enumeration(name)
            } else {
                .any
            }
        case .list(let element): .list(checked(element))
        case .optional(let wrapped): .optional(checked(wrapped))
        }
    }

    /// The fields of a record type or of a built-in value with members.
    func fields(of type: CheckedType) -> [String: Field]? {
        switch type {
        case .record(let name): return records[name]
        case .price:
            return [
                "amount": Field(type: .decimal, isSensitive: false),
                "currency": Field(type: .string, isSensitive: false)
            ]
        case .image: return ["label": Field(type: .optional(.string), isSensitive: false)]
        case .stockStatus:
            return [
                "status": Field(type: .enumeration("#stockStatus"), isSensitive: false),
                "remaining": Field(type: .optional(.integer), isSensitive: false),
                "isAvailable": Field(type: .bool, isSensitive: false)
            ]
        case .ratingSummary:
            return [
                "average": Field(type: .number, isSensitive: false), "count": Field(type: .integer, isSensitive: false)
            ]
        case .presence:
            return [
                "isOnline": Field(type: .bool, isSensitive: false),
                "lastSeen": Field(type: .optional(.date), isSensitive: false)
            ]
        default: return nil
        }
    }

    // MARK: Relations

    /// Whether a value of type `actual` may be used where `expected` is.
    func isAssignable(_ actual: CheckedType, to expected: CheckedType) -> Bool {
        if actual == expected || actual == .any || expected == .any { return true }
        switch (actual, expected) {
        case (.integerLiteral, .integer), (.integerLiteral, .number), (.integerLiteral, .decimal): return true
        case (.numberLiteral, .number), (.numberLiteral, .decimal): return true
        case (.stringLiteral, .string), (.stringLiteral, .id): return true
        case (.stringLiteral(let values), .enumeration(let name)): return values.isSubset(of: enumerations[name] ?? [])
        case (.null, .optional): return true
        case (.optional(let wrapped), .optional(let expectedWrapped)): return isAssignable(wrapped, to: expectedWrapped)
        case (_, .optional(let expectedWrapped)): return isAssignable(actual, to: expectedWrapped)
        case (.list(let element), .list(let expectedElement)): return isAssignable(element, to: expectedElement)
        default: return false
        }
    }

    /// The one type two values share, as both branches of a conditional or both sides of `==` must; nil when none.
    func unify(_ lhs: CheckedType, _ rhs: CheckedType) -> CheckedType? {
        if lhs == rhs { return lhs }
        switch (lhs, rhs) {
        case (.any, _): return rhs
        case (_, .any): return lhs
        case (.stringLiteral(let left), .stringLiteral(let right)): return .stringLiteral(left.union(right))
        case (.integerLiteral, .numberLiteral), (.numberLiteral, .integerLiteral): return .numberLiteral
        case (.null, .optional), (.optional, .null): return lhs == .null ? rhs : lhs
        case (.null, _): return .optional(rhs)
        case (_, .null): return .optional(lhs)
        case (.optional(let left), .optional(let right)): return unify(left, right).map(CheckedType.optional)
        case (.optional(let left), _): return unify(left, rhs).map(CheckedType.optional)
        case (_, .optional(let right)): return unify(lhs, right).map(CheckedType.optional)
        case (.list(let left), .list(let right)): return unify(left, right).map(CheckedType.list)
        default:
            if isAssignable(lhs, to: rhs) { return rhs }
            if isAssignable(rhs, to: lhs) { return lhs }
            return nil
        }
    }

    /// A literal's type made concrete, for a result that's stored: an integer literal becomes an integer.
    func concrete(_ type: CheckedType) -> CheckedType {
        switch type {
        case .integerLiteral: .integer
        case .numberLiteral: .decimal
        case .stringLiteral: .string
        case .list(let element): .list(concrete(element))
        case .optional(let wrapped): .optional(concrete(wrapped))
        default: type
        }
    }
}

/// What a formula may read where it's written: the type of each root, and the paths proven present there.
struct FormulaContext: Sendable {
    /// The roots by name.
    var roots: [String: TypedValue]
    /// Paths proven not null where the formula is, by an enclosing `if` or a data phase's `loaded` slot.
    var facts: Set<String> = []

    func adding(_ facts: Set<String>) -> FormulaContext {
        var context = self
        context.facts.formUnion(facts)
        return context
    }

    func binding(_ name: String, to value: TypedValue) -> FormulaContext {
        var context = self
        context.roots[name] = value
        return context
    }
}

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

    private func type(
        of syntax: FormulaSyntax,
        in context: FormulaContext,
        elements: inout [TypedValue]
    ) throws(FormulaTypeError) -> TypedValue {
        switch syntax {
        case .null: return TypedValue(.null)
        case .bool: return TypedValue(.bool)
        case .integer: return TypedValue(.integerLiteral)
        case .number: return TypedValue(.numberLiteral)
        case .string(let text): return TypedValue(.stringLiteral([text]))
        case .name(let name):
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
        case .member(let base, let member):
            let baseValue = try type(of: base, in: context, elements: &elements)
            let path = syntax.path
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
        case .index(let base, let index):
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
        case .unary(.not, let operand):
            let value = try type(of: operand, in: context, elements: &elements)
            try expect(value, .bool, "'!'")
            return TypedValue(.bool, isSensitive: value.isSensitive)
        case .unary(.negate, let operand):
            let value = try type(of: operand, in: context, elements: &elements)
            guard value.type.isNumeric || value.type == .duration || value.type == .any else {
                throw FormulaTypeError(
                    code: .typeMismatch,
                    message: "'-' negates a number or a duration, not \(value.type)."
                )
            }
            return value
        case .binary(let operation, let lhs, let rhs):
            return try binary(operation, lhs, rhs, in: context, elements: &elements)
        case .conditional(let condition, let then, let otherwise):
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
        case .call(let function, let arguments):
            return try call(function, arguments, in: context, elements: &elements)
        }
    }

    private func narrowed(_ value: TypedValue, path: String, in context: FormulaContext) -> TypedValue {
        guard case .optional(let wrapped) = value.type, context.facts.contains(path) else { return value }
        return TypedValue(wrapped, isSensitive: value.isSensitive)
    }

    private func listElement(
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

    private func expect(_ value: TypedValue, _ type: CheckedType, _ what: String) throws(FormulaTypeError) {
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

    // MARK: Operators

    private func binary(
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
            guard let shared = table.unify(left.type, right.type), isEquatable(shared) else {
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
                    '\(operation.rawValue)' compares numbers, dates, durations or prices of one type; these are \
                    \(left.type) and \(right.type).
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
            case (.price, .price, .add), (.price, .price, .subtract):
                return TypedValue(.price, isSensitive: isSensitive)
            case (.price, .integer, .multiply), (.price, .integerLiteral, .multiply), (.integer, .price, .multiply),
                 (.integerLiteral, .price, .multiply):
                return TypedValue(.price, isSensitive: isSensitive)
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

    private func isEquatable(_ type: CheckedType) -> Bool {
        switch type {
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .integerLiteral, .numberLiteral,
             .stringLiteral, .enumeration, .null, .any: true
        case .optional(let wrapped): isEquatable(wrapped)
        default: false
        }
    }

    private func isOrdered(_ type: CheckedType) -> Bool {
        switch type {
        case .integer, .number, .decimal, .integerLiteral, .numberLiteral, .date, .duration, .price, .any: true
        default: false
        }
    }

    // MARK: Functions

    private func call(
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
                guard let term = second, term.type.isNumeric || term.type == .price || term.type == .any else {
                    throw mismatch("sum adds numbers or prices, one for each element.")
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
                throw mismatch("\(function.rawValue) compares numbers, dates, durations or prices.")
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
        case .price:
            try expect(first, .decimal, "price's amount")
            guard rest[0].type.isText || rest[0].type == .any else {
                throw mismatch("price's currency is text, such as 'INR'.")
            }
            return TypedValue(.price, isSensitive: isSensitive)
        case .discount:
            try expect(first, .price, "discount")
            try expect(rest[0], .price, "discount")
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

    private func expectText(_ value: TypedValue, _ function: FormulaFunction) throws(FormulaTypeError) {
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
