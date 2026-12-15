import NamusSyntax

// Expressions (spec 8.5.4, 8.5.5, 8.5.8): each is typed where it stands, literals adapting to what the place
// expects, and an error stops at its expression.

extension FileChecker {
    /// Checks the expression `node` where `expected` is expected, and gives its value; nil when an error stopped it,
    /// which is reported (8.5.5). The value is as sensitive as what it reads (8.6), which the enclosing expression
    /// reads too. An expression that stands alone and is no constant lowers to a formula, which holds no list: a
    /// list literal in it is D38, at its `[` (9.3).
    mutating func value(_ node: SyntaxNode, expecting expected: StaticType? = nil, in scope: LocalScope) -> Typed? {
        let enclosing = reading
        reading = .plain
        expressionDepth += 1
        defer {
            reading = enclosing.joined(reading)
            expressionDepth -= 1
        }
        switch meaning(node, expecting: expected, in: scope) {
        case .value(var typed)?:
            if expressionDepth == 1, !typed.isConstant, let bracket = Self.firstListBracket(in: node) {
                reportLater("a list literal that would be part of a formula", at: span(bracket))
                return nil
            }
            if let type = typed.type { model.types[CheckedModel.NodeID(node, in: tree)] = type }
            typed.sensitivity = reading
            return typed
        case .namespace?, .typeName?:
            report(.typeMismatch, at: node.span, rule: "8.5.4", "`\(node.text)` names no value.")
            return nil
        case nil:
            return nil
        }
    }

    /// Checks `node` and holds it to `expected` (8.5.4): N0401 when it isn't accepted, N0406 when it is optional and
    /// not proven present (8.5.8). Gives the value when it is accepted.
    @discardableResult
    mutating func place(_ node: SyntaxNode, as expected: StaticType, in scope: LocalScope) -> Typed? {
        guard let typed = value(node, expecting: expected, in: scope) else { return nil }
        return accept(typed, at: node, as: expected, in: scope) ? typed : nil
    }

    /// The `[` of the first list literal in `node`, in source order, if it holds one.
    static func firstListBracket(in node: SyntaxNode) -> Token? {
        var pending = [node]
        while let next = pending.popLast() {
            if next.kind == .listLiteral { return next.tokens.first }
            pending += next.nodes.reversed()
        }
        return nil
    }

    /// Whether `typed`, the value of `node`, is accepted where `expected` is expected; reports why not. In a text
    /// place, an expression that gives a constant string is N0404 first (8.7.1).
    mutating func accept(_ typed: Typed, at node: SyntaxNode, as expected: StaticType, in scope: LocalScope) -> Bool {
        if expected.unwrapped == .text, !textPlace(typed, at: node) { return false }
        guard let actual = typed.type else {
            if expected.isOptional { return true }
            report(.typeMismatch, at: node.span, rule: "8.5.4", "`null` stands where a value is required.")
            return false
        }
        if accepts(expected, actual) { return true }
        if case .optional(let wrapped) = actual, accepts(expected, wrapped) {
            if let path = typed.path, scope.proven.contains(path) { return true }
            report(.optionalNotProven, at: node.span, rule: "8.5.8", "This value may be `null` here. Write "
                   + "`\(node.text) ?? fallback`, or test it with `!= null` first.")
            return false
        }
        report(.typeMismatch, at: node.span, rule: "8.5.4",
               "A value of type `\(Self.written(actual))` stands where `\(Self.written(expected))` is expected.")
        return false
    }

    /// Whether a value of type `actual` is accepted where `expected` is expected, literals aside (8.5.4, 8.7.1).
    func accepts(_ expected: StaticType, _ actual: StaticType) -> Bool {
        if expected == actual { return true }
        if case .optional(let wrapped) = expected { return accepts(wrapped, actual) || actual == expected }
        if expected == .text { return actual == .string || actual == .id }
        return false
    }

    /// The meaning of the expression `node` where `expected` is expected. An expression taller than
    /// ``FileChecker/tallestExpression`` is N0118 at step 5 (8.12), and isn't walked.
    mutating func meaning(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Meaning? {
        guard heights.height(of: node) <= Self.tallestExpression else {
            report(.formulaTooComplex, at: node.span, rule: "11.10", step: .intermediateRepresentation,
                   "This expression nests deeper than a formula may: split it with `let`, or into states.")
            return nil
        }
        switch node.kind {
        case .literalExpression: return literal(node, expecting: expected, in: scope).map(Meaning.value)
        case .nameExpression: return name(node, in: scope)
        case .memberExpression: return member(node, in: scope)
        case .callExpression: return call(node, expecting: expected, in: scope)
        case .implicitMemberExpression: return implicitMember(node, expecting: expected, in: scope).map(Meaning.value)
        case .binaryExpression: return binary(node, expecting: expected, in: scope).map(Meaning.value)
        case .prefixExpression: return prefix(node, in: scope).map(Meaning.value)
        case .conditionalExpression: return conditional(node, expecting: expected, in: scope).map(Meaning.value)
        case .indexExpression: return index(node, in: scope).map(Meaning.value)
        case .parenthesizedExpression:
            return node.nodes.first.flatMap { meaning($0, expecting: expected, in: scope) }
        case .listLiteral: return list(node, expecting: expected, in: scope).map(Meaning.value)
        case .mapLiteral:
            reportLater("a map literal outside a property whose table gives a map", at: node.span)
            return nil
        case .recordUpdateExpression:
            let with = node.ownTokens.first { text($0) == "with" }
            reportLater("`.with(…)`", at: with.map(span) ?? node.span)
            return nil
        case .lambda, .bindingReference:
            report(.typeMismatch, at: node.span, rule: "8.5.6", node.kind == .lambda
                   ? "A lambda stands only as the argument of a list function." : "A binding reference stands only "
                   + "where a parameter takes a binding.")
            return nil
        default:
            return nil
        }
    }

    // MARK: - Literals

    /// A literal: a number, a duration, a string, `true`, `false` or `null`, adapting to `expected` (8.5.4).
    private mutating func literal(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Typed? {
        guard let token = node.tokens.first else { return nil }
        let wanted = expected?.unwrapped
        switch token.kind {
        case .integerLiteral:
            let type: StaticType = wanted == .number || wanted == .decimal ? wanted ?? .integer : .integer
            return Typed(type, constant: true, literal: .integer)
        case .decimalLiteral:
            return Typed(wanted == .number ? .number : .decimal, constant: true, literal: .decimal)
        case .durationLiteral:
            return Typed(.duration, constant: true)
        case .stringLiteral, .blockStringLiteral:
            return string(token, expecting: wanted, in: scope)
        default:
            switch text(token) {
            case "true", "false": return Typed(.bool, constant: true)
            case "null": return .null
            default: return nil
            }
        }
    }

    /// A string literal: outside a text place, one with an interpolation is N1201 (8.7.2); in one, its
    /// interpolations bound and each a value a person can read, and the words it lowers to (8.7.3); and where an
    /// `id` is expected, held to the id rule (8.5.4).
    mutating func string(_ token: Token, expecting wanted: StaticType?, in scope: LocalScope) -> Typed? {
        guard let value = tree.value(ofString: token) else { return nil }
        if wanted != .text, reportInterpolation(in: value) { return nil }
        var kinds: [Placeholder.Kind] = []
        for case .interpolation(let path, let range) in value.parts {
            guard let typed = interpolation(path, at: range, in: scope),
                  let kind = placeholderKind(of: typed, at: tree.source.span(range), in: scope) else { return nil }
            kinds.append(kind)
        }
        let words = wanted == .text ? declarationName.map { Words(value.parts, kinds: kinds, declaration: $0) } : nil
        guard let text = value.plainText else {
            var typed = Typed(.text)
            typed.words = words
            return typed
        }
        if wanted == .id {
            guard IDRule.isID(text) else {
                report(.typeMismatch, at: span(token), rule: "8.5.4", found: self.text(token), "An id is 1 to 128 "
                       + "Unicode scalars, none of them white space, so this string can't stand as one.")
                return nil
            }
            return Typed(.id, constant: true, literal: .string(text))
        }
        var typed = Typed(wanted == .text ? .text : .string, constant: true, literal: .string(text))
        typed.words = words
        return typed
    }

    /// Binds an interpolation's path, written at `range`: its first name, then each field (8.4.2), each kept where
    /// it is written for lowering. Gives its value, or nil when an error stopped it.
    private mutating func interpolation(_ path: String, at range: Range<Int>, in scope: LocalScope) -> Typed? {
        let first = path.prefix { $0 != "." && $0 != "[" }
        let firstSpan = tree.source.span(range.lowerBound..<range.lowerBound + first.utf8.count)
        guard var current = nameMeaning(String(first), at: firstSpan, in: scope) else { return nil }
        keep(current, writtenAt: range.lowerBound)
        var offset = range.lowerBound + first.utf8.count
        var rest = path.dropFirst(first.count)
        while let next = rest.first {
            if next == "[" {
                let index = rest.prefix { $0 != "]" }
                rest = rest.dropFirst(index.count + 1)
                offset += index.utf8.count + 1
                guard case .value(let typed) = current, case .list(let element)? = typed.type else { return nil }
                current = .value(Typed(element))
                continue
            }
            let field = rest.dropFirst().prefix { $0 != "." && $0 != "[" }
            let fieldSpan = tree.source.span(offset + 1..<offset + 1 + field.utf8.count)
            guard let found = memberMeaning(of: current, String(field), at: fieldSpan, baseSpan: firstSpan,
                                            in: scope) else { return nil }
            keep(found, writtenAt: offset + 1)
            current = found
            rest = rest.dropFirst(field.count + 1)
            offset += field.utf8.count + 1
        }
        guard case .value(let typed) = current else {
            report(.typeMismatch, at: tree.source.span(range), rule: "8.7.2", "`\(path)` names no value.")
            return nil
        }
        return typed
    }

    // MARK: - Names and paths

    /// A name: a local name, a name of the declaration, or a name of the language, the vocabulary or the project.
    private mutating func name(_ node: SyntaxNode, in scope: LocalScope) -> Meaning? {
        guard let token = node.tokens.first else { return nil }
        let found = nameMeaning(text(token), at: span(token), in: scope)
        keep(found, at: node)
        return found
    }

    /// Keeps what the name or path `node` resolves to, when it gives a value, for lowering (9.2).
    private mutating func keep(_ meaning: Meaning?, at node: SyntaxNode) {
        guard case .value(let typed)? = meaning, let resolution = typed.resolution else { return }
        model.resolutions[CheckedModel.NodeID(node, in: tree)] = resolution
    }

    /// Keeps what a name of an interpolation, written at `offset`, resolves to, when it gives a value (9.2).
    private mutating func keep(_ meaning: Meaning, writtenAt offset: Int) {
        guard case .value(let typed) = meaning, let resolution = typed.resolution else { return }
        model.interpolations[CheckedModel.TextID(file: tree.source.path, offset: offset)] = resolution
    }

    /// What the name `name`, written at `span`, means where `scope` is; reports a name nothing declares (8.4.3).
    mutating func nameMeaning(_ name: String, at span: SourceSpan, in scope: LocalScope) -> Meaning? {
        if let symbol = lookup(name, in: scope) {
            if case .forPosition = symbol.resolution, let declared = symbol.declaredAt,
               scope.isEnclosingPosition(declaredAt: declared.start) {
                reportLater("reading the position of an enclosing `for` inside a nested `for`", at: span)
                return nil
            }
            if let declared = symbol.declaredAt, scope.effectNames.isStale(declared.start) {
                reportLater(scope.effectNames.isCatchName(declared.start)
                            ? "reading a `catch` name in the `catch` block of a nested `do`"
                            : "reading a result name where `result` is another effect's", at: span)
                return nil
            }
            reading.join(symbol.sensitivity)
            return .value(Typed(symbol.type, path: name, resolution: symbol.resolution)).withSource(symbol)
        }
        if let global = global(name) { return global }
        if name.first?.isUppercase == true {
            reportUnknown(.unknownType, name, at: span, among: context.types.typeNames, "where a type is written")
        } else {
            reportUnknown(.unknownName, name, at: span, among: visibleValues(in: scope), "here")
        }
        return nil
    }

    /// A path `a.b`: `b` inside what `a` names (8.4.2).
    private mutating func member(_ node: SyntaxNode, in scope: LocalScope) -> Meaning? {
        guard let base = node.nodes.first, let field = node.ownTokens.last(where: { $0.kind == .name }),
              let meaning = meaning(base, expecting: nil, in: scope) else { return nil }
        let found = memberMeaning(of: meaning, text(field), at: span(field), baseSpan: base.span, in: scope)
        keep(found, at: node)
        return found
    }

    /// What `field`, written at `span` after a `.`, names inside `base` (8.4.2).
    mutating func memberMeaning(
        of base: Meaning, _ field: String, at span: SourceSpan, baseSpan: SourceSpan, in scope: LocalScope
    ) -> Meaning? {
        switch base {
        case .namespace(let namespace):
            return namespaceMember(namespace, field, at: span)
        case .typeName:
            report(.typeMismatch, at: baseSpan, rule: "8.5.4", "A TypeName names no value.")
            return nil
        case .value(let typed):
            guard var type = typed.type else {
                report(.typeMismatch, at: baseSpan, rule: "8.5.4", "`null` has no fields.")
                return nil
            }
            if case .optional(let wrapped) = type {
                guard let path = typed.path, scope.proven.contains(path) else {
                    report(.optionalNotProven, at: baseSpan, rule: "8.5.8", "This value may be `null` here. Test it "
                           + "with `!= null` first.")
                    return nil
                }
                type = wrapped
            }
            let fields = fields(of: type, source: typed.source != nil)
            guard let fieldType = fields[field] else {
                reportUnknown(.unknownName, field, at: span, among: Array(fields.keys), "in this value")
                return nil
            }
            if case .record(let record) = type,
               let symbol = context.signatures.fields[record]?.first(where: { $0.name == field }) {
                reading.join(symbol.sensitivity)
            }
            let resolution = typed.source.map { Resolution.sourceStatus(source: $0, field: field) } ?? .field(field)
            return .value(Typed(fieldType, path: typed.path.map { $0 + "." + field }, resolution: resolution))
        }
    }

    /// The fields a value of `type` has (8.4.2).
    func fields(of type: StaticType, source: Bool) -> [String: StaticType] {
        if source { return ["isRefreshing": .bool, "hasMore": .bool] }
        switch type {
        case .error: return ["kind": .builtInEnumeration(.errorKind)]
        case .money: return ["amount": .decimal, "currency": .string]
        case .image: return ["url": .string, "label": .string]
        case .record(let name):
            var fields: [String: StaticType] = [:]
            for symbol in context.signatures.fields[name] ?? [] { fields[symbol.name] = symbol.type ?? .string }
            return fields
        default: return [:]
        }
    }

    /// What `field` names inside a root, an effect area, a capability or a library file (8.4.2).
    private mutating func namespaceMember(_ namespace: Namespace, _ field: String, at span: SourceSpan) -> Meaning? {
        switch namespace {
        case .root(let root):
            return rootMember(root, field, at: span).map(Meaning.value)
        case .effectArea(let area):
            if let effect = BuiltInEffect(area: area, name: field) { return .namespace(.effect(effect.rawValue)) }
            let names = BuiltInEffect.allCases.filter { $0.area == area }.map(\.name)
            reportUnknown(.unknownName, field, at: span, among: names, "in `\(area)`")
        case .capabilities(let first):
            let names = context.vocabulary.capabilities.map(\.name).filter { $0.hasPrefix(first + ".") }
            if names.contains(first + "." + field) { return .namespace(.effect(first + "." + field)) }
            reportUnknown(.unknownName, field, at: span, among: names.map { String($0.dropFirst(first.count + 1)) },
                          "in `\(first)`")
        case .library(let library):
            let endpoints = context.signatures.endpoints[library] ?? [:]
            if endpoints[field] != nil { return .namespace(.endpoint(library: library, name: field)) }
            reportUnknown(.unknownEndpoint, field, at: span, among: Array(endpoints.keys), "in `\(library)`")
        case .effect, .endpoint:
            break
        }
        return nil
    }

    /// What `field` names inside `root` (8.4.2): a state of the manifest, a value of the settings file, or a value of
    /// `env`, each the path 9.2 gives it.
    private mutating func rootMember(_ root: Root, _ field: String, at span: SourceSpan) -> Typed? {
        switch root {
        case .app:
            if let state = context.signatures.appStates.first(where: { $0.name == field }) {
                reading.join(state.sensitivity)
                return Typed(state.type, path: "app." + field, resolution: .appState(field))
            }
            reportUnknown(.unknownState, field, at: span, among: context.signatures.appStates.map(\.name),
                          "among the manifest's states")
        case .settings:
            guard let settings = context.signatures.settings else { return nil }
            if let type = settings[field] { return Typed(type, path: "settings." + field, resolution: .setting(field)) }
            reportUnknown(.unknownName, field, at: span, among: Array(settings.keys),
                          context.signatures.settingsFile == nil
                              ? "in `settings`, since the project has no settings file" : "in the settings file")
        case .env:
            if let type = Self.environment[field] {
                return Typed(type, path: "env." + field, resolution: .environment(field))
            }
            reportUnknown(.unknownName, field, at: span, among: Array(Self.environment.keys), "in `env`")
        }
        return nil
    }

    /// The values of `env` (8.4.2), typed as the 0.1 format gives them.
    static let environment: [String: StaticType] = [
        "locale": .string, "layoutDirection": .string, "colorScheme": .string, "dynamicTypeSize": .string,
        "isAccessibilitySize": .bool, "reduceMotion": .bool, "horizontalSizeClass": .string, "isOnline": .bool,
        "now": .date
    ]

    /// A type as the source writes it, for a message.
    static func written(_ type: StaticType) -> String {
        switch type {
        case .list(let element): "list<\(written(element))>"
        case .optional(let wrapped): written(wrapped) + "?"
        case .loadable(let element): "loadable<\(written(element))>"
        case .record(let name), .enumeration(let name): name
        case .builtInRecord(let record): record.rawValue
        case .builtInEnumeration(let enumeration): enumeration.rawValue
        case .entries(let word): "a \(word.rawValue)"
        default: "\(type)"
        }
    }
}

extension Meaning {
    /// The meaning, with what `symbol` is: a source's value has the fields of a source (8.4.2).
    func withSource(_ symbol: Symbol) -> Meaning {
        guard case .value(var typed) = self, case .source(let source) = symbol.resolution else { return self }
        typed.source = source
        return .value(typed)
    }
}
