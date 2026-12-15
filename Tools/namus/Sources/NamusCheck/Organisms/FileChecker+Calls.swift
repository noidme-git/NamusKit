import NamusSyntax

// Calls (spec 8.5.6, 8.9.2): what a callee names, from its first name to its last, the built-in functions, and how
// arguments match parameters.

/// What a callee names (8.5.6).
enum Callee: Sendable {
    /// A built-in function.
    case function(String)
    /// An action of the declaration.
    case action(String)
    /// A built-in effect or a capability, such as `navigate.push`.
    case effect(String)
    /// An endpoint of a library file.
    case endpoint(library: String, name: String)
    /// A screen, a native screen, a component, an atom, or a record or enumeration type.
    case typeName(NamedType)
    /// A value, which can't be called.
    case value

    /// What the model keeps at the callee's node (9.2): what runs, nil for a TypeName or a value, which no call of
    /// a callee runs. An effect whose first name is an effect area is built in; any other is a capability's.
    var resolution: Resolution? {
        switch self {
        case .function(let name): .function(name)
        case .action(let name): .action(name)
        case .effect(let name):
            if BuiltInEffect(rawValue: name) == nil {
                .capability(name)
            } else {
                .effect(name)
            }
        case .endpoint(let library, let name): .endpoint(library: library, name: name)
        case .typeName, .value: nil
        }
    }
}

/// Where a callee stands, which decides the code of an unknown name in it (8.4.3).
enum CalleePlace: Sendable {
    /// In an expression.
    case expression
    /// A call statement of an action.
    case statement
    /// The value of a `source`, which calls an endpoint.
    case sourceValue
}

/// A parameter as a call matches arguments to it (8.9.2).
struct CallParameter: Sendable {
    /// Its name, which a labelled argument gives.
    let name: String
    /// Its type; nil when its declaration has an error.
    let type: StaticType?
    /// Whether an argument without a label takes it.
    let isPositional: Bool
    /// Whether every call gives it.
    let isRequired: Bool
    /// Whether it takes a constant (8.5.7), or a binding reference.
    let input: Vocabulary.Input
    /// Where its value goes, which says whether it takes a sensitive one (8.6).
    var sink = FlowSink.open
    /// The place of 8.9.1 its argument stands in when the argument is a call that draws a view rather than a value:
    /// the `fallback` modifier's (8.9.3). Nil for a value.
    var drawnAt: TypeNamePlace?
    /// The screen or the component whose parameter it is, for the rule of 8.7.1; nil for any other's.
    var declaration: String?
}

extension FileChecker {
    /// A call in an expression (8.5.6): of a built-in function, or of a screen where a screen call is expected. An
    /// effect here is N1205, and anything else that can't be called N1107, at the callee.
    mutating func call(_ node: SyntaxNode, expecting expected: StaticType?, in scope: LocalScope) -> Meaning? {
        guard let calleeNode = node.nodes.first else { return nil }
        let arguments = node.node(.arguments)
        switch callee(calleeNode, at: .expression, in: scope) {
        case .function(let name)?:
            return functionCall(name, arguments, at: calleeNode, expecting: expected, in: scope).map(Meaning.value)
        case .typeName(.type)?:
            reportLater("building a record of the project in an expression", at: calleeNode.span)
            return nil
        case .typeName(let named)?:
            report(.wrongCallee, at: calleeNode.span, rule: "8.9.1", found: calleeNode.text, "`\(calleeNode.text)` is "
                   + "\(named.kind), which no expression calls: it calls a function, or builds the built-in record "
                   + "its property takes.")
            return nil
        case .value?:
            report(.wrongCallee, at: calleeNode.span, rule: "8.5.6", "This names no function, and no value can be "
                   + "called.")
            return nil
        case .action?, .effect?:
            report(.effectOutsideAction, at: calleeNode.span, rule: "8.11.2", "An effect is called only as an action "
                   + "statement, on its own, as the value of `let`, or as the whole right side of an assignment.")
            return nil
        case .endpoint(let library, let name)?:
            let hasBackend = context.signatures.endpoints[library]?[name]?.hasBackend == true
            report(hasBackend ? .effectOutsideAction : .wrongCallee, at: calleeNode.span, rule: "8.5.6", hasBackend
                   ? "A call of an endpoint with a `backend` is an effect, called only as an action statement."
                   : "An endpoint without a `backend` isn't an effect, and can't be called here.")
            return nil
        case nil:
            return nil
        }
    }

    /// What the callee `node` names (8.5.6), with an unknown name reported as 8.4.3 says for `place`. The model
    /// keeps what runs at the callee's node.
    mutating func callee(_ node: SyntaxNode, at place: CalleePlace, in scope: LocalScope) -> Callee? {
        guard let names = Self.names(of: node) else { return .value }
        let found = names.count == 1 ? nameCallee(names[0], at: place, in: scope)
            : pathCallee(names, at: place, in: scope)
        if let resolution = found?.resolution { model.resolutions[CheckedModel.NodeID(node, in: tree)] = resolution }
        return found
    }

    /// A callee of one name: a built-in function, an action of the declaration, or a TypeName.
    private mutating func nameCallee(_ token: Token, at place: CalleePlace, in scope: LocalScope) -> Callee? {
        let name = text(token)
        if place != .sourceValue, BuiltInFunctions.arities[name] != nil { return .function(name) }
        if case .action? = declaration[name]?.resolution {
            _ = lookup(name, in: scope)
            return .action(name)
        }
        if lookup(name, in: scope) != nil { return .value }
        switch global(name) {
        case .typeName(let named)?: return .typeName(named)
        case .namespace?, .value?: return .value
        case nil: break
        }
        if name.first?.isUppercase == true {
            reportUnknownType(name, at: span(token))
        } else if place == .statement {
            let actions = declaration.values.filter { if case .action = $0.resolution { true } else { false } }
            reportUnknown(.unknownActionList, name, at: span(token), among: actions.map(\.name),
                          "among the actions here")
        } else {
            reportUnknown(.unknownFunction, name, at: span(token), among: Array(BuiltInFunctions.arities.keys),
                          "among the functions")
        }
        return nil
    }

    /// A callee of names joined by `.`: an effect, a capability's or an endpoint, bound from its first name on.
    private mutating func pathCallee(_ names: [Token], at place: CalleePlace, in scope: LocalScope) -> Callee? {
        let first = names[0]
        let firstName = text(first)
        let known = knownByPlace(firstName)
        guard known != nil || lookup(firstName, in: scope) != nil || global(firstName) != nil else {
            let libraries = Array(context.scope.libraries.keys)
            if place == .sourceValue {
                reportUnknown(.unknownEndpoint, firstName, at: span(first), among: libraries, "among the library files")
            } else {
                let names = Array(BuiltInEffect.areas.union(context.vocabulary.capabilityFirstNames).union(libraries))
                reportUnknown(.unknownName, firstName, at: span(first), among: names,
                              "among the effect areas, the capabilities and the library files")
            }
            return nil
        }
        guard var meaning = known.map(Meaning.namespace) ?? nameMeaning(firstName, at: span(first), in: scope)
        else { return nil }
        for name in names.dropFirst() {
            guard let next = memberMeaning(of: meaning, text(name), at: span(name), baseSpan: span(first), in: scope)
            else { return nil }
            meaning = next
        }
        switch meaning {
        case .namespace(.effect(let effect)): return .effect(effect)
        case .namespace(.endpoint(let library, let name)): return .endpoint(library: library, name: name)
        default: return .value
        }
    }

    /// The names of a callee written as names joined by `.`, or nil for any other callee. The chain is walked with
    /// a loop, since no bracket bounds its length.
    static func names(of node: SyntaxNode) -> [Token]? {
        var names: [Token] = []
        var node = node
        while node.kind == .memberExpression {
            guard let base = node.nodes.first, let last = node.ownTokens.last(where: { $0.kind == .name }) else {
                return nil
            }
            names.append(last)
            node = base
        }
        guard node.kind == .nameExpression, let first = node.tokens.first else { return nil }
        names.append(first)
        return names.reversed()
    }

    // MARK: - Built-in functions

    /// A call of the built-in function `name` (8.5.6): its arguments typed, and its result.
    mutating func functionCall(
        _ name: String, _ arguments: SyntaxNode?, at callee: SyntaxNode, expecting expected: StaticType?,
        in scope: LocalScope
    ) -> Typed? {
        let values = arguments?.nodes.filter { $0.kind == .argument } ?? []
        guard let arity = BuiltInFunctions.arities[name] else { return nil }
        if values.count > arity.upperBound {
            report(.wrongArgumentCount, at: values[arity.upperBound].span, rule: "8.5.6",
                   "`\(name)` takes \(arity.upperBound) argument\(arity.upperBound == 1 ? "" : "s").")
            return nil
        }
        if values.count < arity.lowerBound {
            let close = arguments?.ownTokens.last.map(span) ?? callee.span
            report(.wrongArgumentCount, at: close, rule: "8.5.6",
                   "`\(name)` takes \(arity.lowerBound) argument\(arity.lowerBound == 1 ? "" : "s").")
            return nil
        }
        for argument in values {
            if let label = argument.ownTokens.first {
                report(.parameterMismatch, at: span(label), rule: "8.9.2", found: text(label),
                       "A built-in function's arguments have no labels.")
                return nil
            }
        }
        return typeFunction(name, values.compactMap(\.nodes.first), expecting: expected, in: scope)
    }

    // MARK: - Arguments

    /// Matches the arguments of a call to `parameters` (8.9.2, CheckArguments), and checks each value.
    @discardableResult
    mutating func checkArguments(
        _ arguments: SyntaxNode?, of parameters: [CallParameter], forAtomOrComponent: Bool, closing: SourceSpan,
        in scope: LocalScope
    ) -> [String: Typed] {
        var given: [String: Typed] = [:]
        var taken: Set<String> = []
        var lastLabelled = -1
        var sawLabel = false
        for argument in arguments?.nodes.filter({ $0.kind == .argument }) ?? [] {
            guard let valueNode = argument.nodes.first else { continue }
            let parameter: CallParameter
            if let label = argument.ownTokens.first {
                sawLabel = true
                let name = text(label)
                guard let index = parameters.firstIndex(where: { $0.name == name && !$0.isPositional }) else {
                    let labels = parameters.filter { !$0.isPositional }.map(\.name)
                    let code: DiagnosticCode = forAtomOrComponent ? .unknownProperty : .parameterMismatch
                    reportUnknown(code, name, at: span(label), rule: "8.9.2", among: labels, "among the labels here")
                    return given
                }
                if taken.contains(name) {
                    report(.givenTwice, at: span(label), rule: "8.9.2", found: name, "`\(name)` is given already.")
                    return given
                }
                if index < lastLabelled {
                    report(.argumentOrder, at: argument.span, rule: "8.9.2", "Labelled arguments are written in "
                           + "the order of the parameters.")
                    return given
                }
                lastLabelled = index
                parameter = parameters[index]
            } else {
                if sawLabel {
                    report(.argumentOrder, at: argument.span, rule: "8.9.2", "An argument without a label comes "
                           + "before the labelled ones.")
                    return given
                }
                guard let next = parameters.first(where: { $0.isPositional && !taken.contains($0.name) }) else {
                    report(.wrongArgumentCount, at: argument.span, rule: "8.9.2", "This takes no more arguments "
                           + "without a label.")
                    return given
                }
                parameter = next
            }
            taken.insert(parameter.name)
            given[parameter.name] = checkValue(valueNode, for: parameter, in: scope)
        }
        if let missing = parameters.first(where: { $0.isRequired && !taken.contains($0.name) }) {
            report(.missingProperty, at: closing, rule: "8.9.2", found: missing.name,
                   "`\(missing.name)` is required, and has no argument.")
        }
        return given
    }

    /// Holds an argument's or a property's value to its parameter (8.9.2, CheckValue). An argument that draws a view
    /// is the call 8.9.1 says it is. Gives the value when the parameter takes it.
    @discardableResult
    mutating func checkValue(_ node: SyntaxNode, for parameter: CallParameter, in scope: LocalScope) -> Typed? {
        if let place = parameter.drawnAt {
            drawnArgument(node, at: place, in: scope)
            return nil
        }
        if parameter.input == .binding {
            guard node.kind == .bindingReference else {
                report(.bindingRequired, at: node.span, rule: "8.9.2", "This parameter takes a binding to a state: "
                       + "write `$` and the state's name.")
                return nil
            }
            binding(node, as: parameter.type, in: scope)
            return nil
        }
        guard node.kind != .bindingReference else {
            report(.typeMismatch, at: node.span, rule: "8.9.2", "This parameter takes a value, not a binding.")
            return nil
        }
        guard let expected = parameter.type else {
            _ = value(node, in: scope)
            return nil
        }
        guard let typed = value(node, expecting: expected, in: scope) else { return nil }
        if parameter.input == .constant, !typed.isConstant {
            report(.constantRequired, at: node.span, rule: "8.5.7", "This takes a constant: a literal, a case, or "
                   + "a list of them.")
            return nil
        }
        guard accept(typed, at: node, as: expected, in: scope) else { return nil }
        flow(typed, at: node, into: parameter.sink)
        if let declaration = parameter.declaration {
            keepArgument(node, to: TextReach.Parameter(declaration: declaration, name: parameter.name),
                         takesString: expected.unwrapped == .string, in: scope)
        }
        return typed
    }

    /// A binding reference `$x`, where a binding to a state of `type` is expected (8.9.2).
    mutating func binding(_ node: SyntaxNode, as type: StaticType?, in scope: LocalScope) {
        let names = node.ownTokens.filter { $0.kind == .name }
        guard let first = names.first else { return }
        guard let symbol = lookup(text(first), in: scope) else {
            if global(text(first)) == nil {
                reportUnknown(.unknownName, text(first), at: span(first), among: visibleValues(in: scope), "here")
            } else {
                report(.bindingNotWritable, at: node.span, rule: "8.9.2", "A binding names a state.")
            }
            return
        }
        switch symbol.resolution {
        case .state, .appState:
            decide(write(of: symbol, at: node.span), in: scope)
            if let type, let stateType = symbol.type, stateType != type {
                report(.typeMismatch, at: node.span, rule: "8.9.2", "The state is a `\(Self.written(stateType))`, "
                       + "and this takes a binding to a `\(Self.written(type))`.")
            }
        default:
            report(.bindingNotWritable, at: node.span, rule: "8.9.2", "A binding names a state.")
        }
    }
}
