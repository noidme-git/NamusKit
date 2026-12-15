import NamusSyntax

// Operators, cases and lists (spec 8.5.4, 8.5.5, 8.5.8).

extension FileChecker {
    /// The types the comparisons take.
    static let ordered: Set<StaticType> = [.integer, .number, .decimal, .string, .date, .duration, .money]
    /// The types `+` and `-` take, both of one type.
    static let additive: Set<StaticType> = [.integer, .number, .decimal, .money, .duration]

    /// A binary operator and its operands (8.5.5).
    mutating func binary(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Typed? {
        let operands = node.nodes
        guard operands.count == 2, let token = node.ownTokens.first, case .punctuator(let symbol) = token.kind
        else { return nil }
        let (left, right) = (operands[0], operands[1])
        switch symbol {
        case .doubleAmpersand, .doubleBar:
            guard place(left, as: .bool, in: scope) != nil else { return nil }
            let inner = symbol == .doubleAmpersand ? scope.proving(tests(left)) : scope
            return place(right, as: .bool, in: inner).map { _ in Typed(.bool) }
        case .doubleQuestionMark:
            return coalescing(left, right, expecting: expected, in: scope)
        case .doubleEquals, .notEquals:
            return equality(left, right, in: scope)
        case .lessThan, .lessThanOrEquals, .greaterThan, .greaterThanOrEquals:
            return sameType([left, right], among: Self.ordered, expecting: nil, rule: "8.5.5", in: scope)
                .map { _ in Typed(.bool) }
        case .plus, .minus:
            let wanted = expected.flatMap { Self.additive.contains($0) ? $0 : nil }
            guard let first = value(left, expecting: wanted, in: scope) else { return nil }
            if first.type?.unwrapped == .date {
                guard present(first, at: left, in: scope) != nil, place(right, as: .duration, in: scope) != nil
                else { return nil }
                return Typed(.date)
            }
            guard let second = value(right, expecting: wanted, in: scope) else { return nil }
            return unify([(left, first), (right, second)], among: Self.additive, rule: "8.5.5", in: scope)
                .map { Typed($0) }
        case .asterisk:
            return product(left, right, expecting: expected, in: scope)
        case .slash:
            return sameType([left, right], among: Self.numeric, expecting: expected, rule: "8.5.5", in: scope)
                .map { Typed($0) }
        case .percent:
            return sameType([left, right], among: [.integer], expecting: nil, rule: "8.5.5", in: scope)
                .map { Typed($0) }
        default:
            return nil
        }
    }

    /// `a ?? b`: `a` optional, then a `b` its fallback (8.5.5).
    private mutating func coalescing(
        _ left: SyntaxNode, _ right: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope
    ) -> Typed? {
        guard let first = value(left, expecting: expected.map { .optional($0.unwrapped) }, in: scope) else {
            return nil
        }
        guard let type = first.type, case .optional(let wrapped) = type else {
            report(.typeMismatch, at: left.span, rule: "8.5.5", "This value is never `null`, so its fallback could "
                   + "never be used. Leave out `??` and what follows it.")
            return nil
        }
        guard let fallback = value(right, expecting: wrapped, in: scope) else { return nil }
        guard accept(Self.adapted(fallback, to: wrapped), at: right, as: .optional(wrapped), in: scope) else {
            return nil
        }
        let isOptional = fallback.type.map { $0.isOptional } ?? true
        return Typed(isOptional ? .optional(wrapped) : wrapped)
    }

    /// `a == b` and `a != b`: two values of one type, `T?` and `T`, or `T?` and `null` (8.5.5).
    private mutating func equality(_ left: SyntaxNode, _ right: SyntaxNode, in scope: LocalScope) -> Typed? {
        guard var first = value(left, in: scope) else { return nil }
        let wantsID = first.type?.unwrapped == .id
        guard var second = value(right, expecting: wantsID ? .id : first.type?.unwrapped, in: scope) else {
            return nil
        }
        if second.type?.unwrapped == .id, case .string(let text)? = first.literal {
            guard IDRule.isID(text) else {
                report(.typeMismatch, at: left.span, rule: "8.5.4", "An id is 1 to 128 Unicode scalars, none of them "
                       + "white space, so this string can't stand as one.")
                return nil
            }
            first.type = .id
        }
        if let type = second.type?.unwrapped { first = Self.adapted(first, to: type) }
        if let type = first.type?.unwrapped { second = Self.adapted(second, to: type) }
        switch (first.type, second.type) {
        case (nil, nil):
            report(.typeMismatch, at: right.span, rule: "8.5.5", "`null` is compared with `null`.")
            return nil
        case (let type?, nil), (nil, let type?):
            if type.isOptional { return Typed(.bool) }
        case (let lhs?, let rhs?):
            if lhs.unwrapped == rhs.unwrapped { return Typed(.bool) }
        }
        report(.typeMismatch, at: right.span, rule: "8.5.5", "Only two values of one type compare.")
        return nil
    }

    /// `a * b`: two numbers of one type, or `money` and `integer` in either order (8.5.5).
    private mutating func product(
        _ left: SyntaxNode, _ right: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope
    ) -> Typed? {
        let wanted = expected.flatMap { Self.numeric.contains($0) ? $0 : nil }
        guard let first = value(left, expecting: wanted, in: scope), let second = value(right, expecting: wanted,
                                                                                         in: scope) else { return nil }
        if first.type?.unwrapped == .money || second.type?.unwrapped == .money {
            let (money, count) = first.type?.unwrapped == .money ? ((left, first), (right, second))
                : ((right, second), (left, first))
            var counted = count.1
            if case .integer? = counted.literal { counted.type = .integer }
            guard accept(money.1, at: money.0, as: .money, in: scope),
                  accept(counted, at: count.0, as: .integer, in: scope) else { return nil }
            return Typed(.money)
        }
        return unify([(left, first), (right, second)], among: Self.numeric, rule: "8.5.5", in: scope).map { Typed($0) }
    }

    /// `!` and prefix `-` (8.5.5).
    mutating func prefix(_ node: SyntaxNode, in scope: LocalScope) -> Typed? {
        guard let operand = node.nodes.first, let token = node.ownTokens.first else { return nil }
        if token.kind == .punctuator(.exclamationMark) {
            return place(operand, as: .bool, in: scope).map { _ in Typed(.bool) }
        }
        guard let typed = value(operand, in: scope), let type = present(typed, at: operand, in: scope) else {
            return nil
        }
        guard Self.numeric.union([.duration]).contains(type) else {
            return mismatch(operand, "a number or a duration", rule: "8.5.5")
        }
        return Typed(type, constant: Self.isNegatedLiteral(node), literal: typed.literal)
    }

    /// `c ? a : b`: a `bool`, then two values that unify (8.5.5); the first branch sees what `c` proves, so a name it
    /// proves present is a `T` there (8.5.8, rule 2).
    mutating func conditional(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Typed? {
        let parts = node.nodes
        let proving = scope.proving(tests(parts.first ?? node))
        guard parts.count == 3, place(parts[0], as: .bool, in: scope) != nil,
              let branch = value(parts[1], expecting: expected, in: proving),
              let second = value(parts[2], expecting: expected, in: scope) else { return nil }
        let first = Self.narrowed(branch, in: proving)
        let lhs = second.type.map { Self.adapted(first, to: $0.unwrapped) } ?? first
        let rhs = first.type.map { Self.adapted(second, to: $0.unwrapped) } ?? second
        switch (lhs.type, rhs.type) {
        case (let type?, nil), (nil, let type?):
            return Typed(type.isOptional ? type : .optional(type))
        case (let left?, let right?) where left == right:
            return Typed(left)
        case (let left?, let right?) where left.unwrapped == right.unwrapped:
            return Typed(.optional(left.unwrapped))
        default:
            report(.typeMismatch, at: parts[2].span, rule: "8.5.5", "The two branches give values of different "
                   + "types.")
            return nil
        }
    }

    /// `typed` as a `T` when it is a `T?` that `scope` proves present (8.5.8), and as it is otherwise.
    static func narrowed(_ typed: Typed, in scope: LocalScope) -> Typed {
        guard case .optional(let wrapped)? = typed.type, let path = typed.path, scope.proven.contains(path) else {
            return typed
        }
        var narrowed = typed
        narrowed.type = wrapped
        return narrowed
    }

    /// `xs[i]`: a list, then an `integer` (8.5.5).
    mutating func index(_ node: SyntaxNode, in scope: LocalScope) -> Typed? {
        let parts = node.nodes
        guard parts.count == 2, let typed = value(parts[0], in: scope),
              let type = present(typed, at: parts[0], in: scope) else { return nil }
        guard case .list(let element) = type else { return mismatch(parts[0], "a list", rule: "8.5.5") }
        return place(parts[1], as: .integer, in: scope).map { _ in Typed(element) }
    }

    /// A list literal: each element accepted where the element type is expected (8.5.4).
    mutating func list(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Typed? {
        let elements = node.nodes
        var constant = true
        if case .list(let element)? = expected?.unwrapped {
            for item in elements {
                guard let typed = place(item, as: element, in: scope) else { return nil }
                constant = constant && typed.isConstant
            }
            return Typed(.list(element), constant: constant, literal: .list)
        }
        var values: [Typed] = []
        for item in elements {
            guard let typed = value(item, in: scope) else { return nil }
            values.append(typed)
        }
        guard let element = values.first(where: { $0.literal == nil })?.type ?? values.first?.type else { return nil }
        for (item, typed) in zip(elements, values) {
            guard accept(Self.adapted(typed, to: element), at: item, as: element, in: scope) else { return nil }
        }
        return Typed(.list(element), constant: values.allSatisfy(\.isConstant), literal: .list)
    }

    /// An implicit member `.c`: a case of the enumeration the place expects, or an entry of the manifest (8.5.4). A
    /// case a vocabulary adds that IR 0.1 does not carry is N0111 from the member's `.`, wherever it is written
    /// (8.5.1).
    mutating func implicitMember(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Typed? {
        guard let name = node.ownTokens.first(where: { $0.kind == .name }) else { return nil }
        let caseName = text(name)
        let wanted = expected?.unwrapped
        let cases: [String]
        var code = DiagnosticCode.unknownName
        switch wanted {
        case .enumeration(let enumeration)?: cases = context.signatures.cases[enumeration] ?? []
        case .builtInEnumeration(let enumeration)?: cases = context.vocabulary.cases(of: enumeration)
        case .entries(let word)?:
            cases = context.signatures.entries[word] ?? []
            code = [.tab: .unknownTab, .backend: .unknownBackend, .link: .unknownLink][word] ?? .unknownName
        default:
            report(.typeMismatch, at: node.span, rule: "8.5.4", "An implicit member stands only where an "
                   + "enumeration is expected.")
            return nil
        }
        guard cases.contains(caseName), let wanted else {
            reportUnknown(code, caseName, at: span(name), among: cases, "among the cases here")
            return nil
        }
        if case .builtInEnumeration(let enumeration) = wanted, let carried = enumeration.casesIRCarries,
           !carried.contains(caseName) {
            report(.notOneOf, at: node.span, rule: "8.5.1", found: caseName, "The vocabulary adds `.\(caseName)` to "
                   + "`\(enumeration.rawValue)`, and IR 0.1 does not carry it. Write a case the language builds in.")
        }
        for argument in node.node(.arguments)?.nodes ?? [] {
            _ = argument.nodes.first.map { value($0, in: scope) }
        }
        model.resolutions[CheckedModel.NodeID(node, in: tree)] = .enumerationCase(caseName)
        return Typed(wanted, constant: node.node(.arguments) == nil)
    }

    /// The names and paths a condition tests present (8.5.8): `x != null`, `null != x`, and the operands of `&&`.
    func tests(_ node: SyntaxNode) -> Set<String> {
        var proven: Set<String> = []
        var pending = [node]
        while let next = pending.popLast() {
            if next.kind == .parenthesizedExpression {
                pending.append(contentsOf: next.nodes.prefix(1))
                continue
            }
            guard next.kind == .binaryExpression, next.nodes.count == 2,
                  let token = next.ownTokens.first, case .punctuator(let symbol) = token.kind else { continue }
            let (left, right) = (next.nodes[0], next.nodes[1])
            if symbol == .doubleAmpersand {
                pending.append(contentsOf: [right, left])
            } else if symbol == .notEquals, isNull(right), let path = path(of: left) {
                proven.insert(path)
            } else if symbol == .notEquals, isNull(left), let path = path(of: right) {
                proven.insert(path)
            }
        }
        return proven
    }

    /// Whether `node` is the literal `null`.
    private func isNull(_ node: SyntaxNode) -> Bool {
        node.kind == .literalExpression && node.tokens.first.map(text) == "null"
    }

    /// The name or path `node` reads, such as `order.note`, or nil for any other expression.
    func path(of node: SyntaxNode) -> String? {
        Self.names(of: node).map { $0.map(text).joined(separator: ".") }
    }
}
