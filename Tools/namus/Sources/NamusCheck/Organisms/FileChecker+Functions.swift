import NamusKitLanguage
import NamusSyntax

// The built-in functions' types (spec 8.5.6): what each takes and gives. The numbers of arguments are checked
// before; a value that doesn't fit is N0401 at it, and an optional one not proven present N0406.

extension FileChecker {
    /// The numeric types the functions and operators take.
    static let numeric: Set<StaticType> = [.integer, .number, .decimal]

    /// The value of a call of `name` with the argument values `arguments`.
    mutating func typeFunction(
        _ name: String, _ arguments: [SyntaxNode], expecting expected: StaticType?, in scope: LocalScope
    ) -> Typed? {
        switch name {
        case "count", "first", "last", "take", "filter", "any", "all", "sum", "contains":
            return listFunction(name, arguments, in: scope)
        case "isEmpty":
            guard let typed = value(arguments[0], in: scope), let type = present(typed, at: arguments[0], in: scope)
            else { return nil }
            guard type.isList || type == .string else {
                return mismatch(arguments[0], "a list or a string", rule: "8.5.6")
            }
            return Typed(.bool)
        case "min", "max", "abs", "clamp":
            return sameType(arguments, among: Self.numeric, expecting: expected, rule: "8.5.6", in: scope)
                .map { Typed($0) }
        case "round", "floor", "ceil":
            return sameType(arguments, among: [.number, .decimal], expecting: expected, rule: "8.5.6", in: scope)
                .map { Typed($0) }
        case "length", "isBlank", "search", "startsWith":
            for argument in arguments where place(argument, as: .string, in: scope) == nil { return nil }
            return Typed(name == "length" ? .integer : .bool)
        case "isBefore":
            for argument in arguments where place(argument, as: .date, in: scope) == nil { return nil }
            return Typed(.bool)
        case "ratio":
            guard sameType(arguments, among: [.number, .money], expecting: nil, rule: "8.5.6", in: scope) != nil
            else { return nil }
            return Typed(.optional(.number))
        case "money", "date", "verbatim":
            return literalFunction(name, arguments, in: scope)
        default:
            return nil
        }
    }

    /// The functions whose first argument is a list (8.5.6).
    private mutating func listFunction(_ name: String, _ arguments: [SyntaxNode], in scope: LocalScope) -> Typed? {
        guard let typed = value(arguments[0], in: scope), let type = present(typed, at: arguments[0], in: scope)
        else { return nil }
        guard case .list(let element) = type else { return mismatch(arguments[0], "a list", rule: "8.5.6") }
        switch name {
        case "count": return Typed(.integer)
        case "first", "last": return Typed(.optional(element))
        case "take": return place(arguments[1], as: .integer, in: scope).map { _ in Typed(type) }
        case "contains": return place(arguments[1], as: element, in: scope).map { _ in Typed(.bool) }
        case "filter", "any", "all":
            guard lambda(arguments[1], parameter: element, of: typed.sensitivity, as: [.bool], in: scope) != nil
            else { return nil }
            return Typed(name == "filter" ? type : .bool)
        default:
            let allowed: Set<StaticType> = arguments.count == 3 ? Self.numeric.union([.money]) : Self.numeric
            guard let result = lambda(arguments[1], parameter: element, of: typed.sensitivity, as: allowed,
                                      in: scope) else { return nil }
            if arguments.count == 3, place(arguments[2], as: result, in: scope) == nil { return nil }
            return Typed(result)
        }
    }

    /// `money(a, c)`, `date(s)` and `verbatim(s)`, constants when their arguments are the right literals (8.5.7).
    private mutating func literalFunction(_ name: String, _ arguments: [SyntaxNode], in scope: LocalScope) -> Typed? {
        switch name {
        case "money":
            guard let amount = place(arguments[0], as: .decimal, in: scope),
                  let currency = place(arguments[1], as: .string, in: scope) else { return nil }
            var isCode = false
            if case .string(let code)? = currency.literal { isCode = ContentRules.isValidCurrencyCode(code) }
            let isAmount = amount.literal != nil || Self.isNegatedLiteral(arguments[0])
            return Typed(.money, constant: isAmount && isCode)
        case "date":
            guard let typed = place(arguments[0], as: .string, in: scope) else { return nil }
            var isDate = false
            if case .string(let text)? = typed.literal { isDate = ContentRules.date(from: text) != nil }
            return Typed(.date, constant: isDate)
        default:
            guard let typed = value(arguments[0], in: scope) else { return nil }
            guard case .string(let words)? = typed.literal else {
                return mismatch(arguments[0], "a string literal with no interpolation", rule: "8.5.6")
            }
            if !(1...200).contains(words.unicodeScalars.count) {
                report(.outOfRange, at: arguments[0].span, rule: "8.10.1", step: .intermediateRepresentation,
                       "`verbatim(s)` holds 1 to 200 characters.")
            }
            return Typed(.text, constant: true)
        }
    }

    /// Whether `node` is `-` directly before an integer or decimal literal.
    static func isNegatedLiteral(_ node: SyntaxNode) -> Bool {
        guard node.kind == .prefixExpression, node.ownTokens.first?.kind == .punctuator(.minus),
              let operand = node.nodes.first, operand.kind == .literalExpression,
              let token = operand.tokens.first else { return false }
        return token.kind == .integerLiteral || token.kind == .decimalLiteral
    }

    /// The type of a lambda argument from `parameter`, an element of a list as sensitive as `elements`, to one of
    /// `results` (8.5.6); D36 for two parameters.
    private mutating func lambda(
        _ node: SyntaxNode, parameter: StaticType, of elements: Sensitivity, as results: Set<StaticType>,
        in scope: LocalScope
    ) -> StaticType? {
        guard node.kind == .lambda else {
            return mismatch(node, "a lambda, such as `x => x.isOn`", rule: "8.5.6").flatMap(\.type)
        }
        let names = node.ownTokens.prefix { $0.kind != .punctuator(.fatArrow) }.filter { $0.kind == .name }
        guard names.count == 1, let name = names.first, let body = node.nodes.last else {
            reportLater("a lambda with two parameters", at: node.span)
            return nil
        }
        let symbol = Symbol(text(name), .lambdaParameter, type: parameter, at: span(name), sensitivity: elements)
        let inner = introducing([symbol], into: scope)
        guard let typed = value(body, expecting: results.count == 1 ? results.first : nil, in: inner),
              let type = present(typed, at: body, in: inner) else { return nil }
        guard results.contains(type) else {
            let names = results.map { Self.written($0) }.sorted().joined(separator: " or ")
            return mismatch(body, names, rule: "8.5.6").flatMap(\.type)
        }
        return type
    }

    /// The values of `arguments`, all of one type among `allowed`, literals adapting to the others (8.5.5); a value
    /// of another type is N0401 by the rule of `rule`, the section of the function or the operator that takes them.
    mutating func sameType(
        _ arguments: [SyntaxNode], among allowed: Set<StaticType>, expecting expected: StaticType?, rule: String,
        in scope: LocalScope
    ) -> StaticType? {
        var values: [(node: SyntaxNode, typed: Typed)] = []
        for argument in arguments {
            guard let typed = value(argument, expecting: expected.flatMap { allowed.contains($0) ? $0 : nil },
                                    in: scope) else { return nil }
            values.append((argument, typed))
        }
        return unify(values, among: allowed, rule: rule, in: scope)
    }

    /// The one type of `values`, checked already, which must be among `allowed`: the type of the first that is no
    /// literal, which the literals adapt to (8.5.4, 8.5.5). One of another type is N0401 by the rule of `rule`.
    mutating func unify(
        _ values: [(node: SyntaxNode, typed: Typed)], among allowed: Set<StaticType>, rule: String,
        in scope: LocalScope
    ) -> StaticType? {
        guard let target = values.first(where: { $0.typed.literal == nil }) ?? values.first else { return nil }
        guard let type = target.typed.type, allowed.contains(type.unwrapped) else {
            let names = allowed.map { Self.written($0) }.sorted().joined(separator: ", ")
            return mismatch(target.node, "one of \(names)", rule: rule).flatMap(\.type)
        }
        let wanted = type.unwrapped
        for (node, typed) in values {
            guard accept(Self.adapted(typed, to: wanted), at: node, as: wanted, in: scope) else { return nil }
        }
        return wanted
    }

    /// `typed`, retyped as `type` when it is a number literal that adapts to it (8.5.4), or a string literal typed
    /// as words beside a `string`, which it then is (8.7.1).
    static func adapted(_ typed: Typed, to type: StaticType) -> Typed {
        var adapted = typed
        switch typed.literal {
        case .integer? where type == .number || type == .decimal: adapted.type = type
        case .decimal? where type == .number: adapted.type = type
        case .string? where type == .string && typed.type == .text: adapted.type = type
        default: break
        }
        return adapted
    }

    /// The type of `typed`, which must be present: N0406 when it is optional and not proven (8.5.8).
    mutating func present(_ typed: Typed, at node: SyntaxNode, in scope: LocalScope) -> StaticType? {
        guard let type = typed.type else {
            report(.typeMismatch, at: node.span, rule: "8.5.4", "`null` stands where a value is required.")
            return nil
        }
        guard case .optional(let wrapped) = type else { return type }
        if let path = typed.path, scope.proven.contains(path) { return wrapped }
        report(.optionalNotProven, at: node.span, rule: "8.5.8", "This value may be `null` here. Write "
               + "`\(node.text) ?? fallback`, or test it with `!= null` first.")
        return nil
    }

    /// N0401 at `node`, which isn't `what`, by the rule of `rule`: the section that defines the place (7.1); nil.
    mutating func mismatch(_ node: SyntaxNode, _ what: String, rule: String) -> Typed? {
        report(.typeMismatch, at: node.span, rule: rule, "This takes \(what).")
        return nil
    }
}
