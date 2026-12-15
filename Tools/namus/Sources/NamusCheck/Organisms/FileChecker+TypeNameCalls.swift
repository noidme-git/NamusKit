import NamusSyntax

// What a TypeName call names (spec 8.9.1): the one place that decides it, for every place of the table: a view
// statement, the argument of `fallback`, `navigate.push` and `navigate.present`, a root and a deep link's `screen`.

extension FileChecker {
    /// What the callee `token`, written as the node `callee`, names at `place` (8.9.1): a kind the place takes, which
    /// the model keeps at `callee` for lowering. Any other name is reported, and gives nil. A TypeName of a kind the
    /// place doesn't take is N1107 at the callee, and so is a name of another kind visible there: a value or an
    /// action of the declaration, a root, an effect area, a capability's first name, a library file or a built-in
    /// function (8.4.1). A name nothing declares is the place's code of 8.4.3, with the names it takes as candidates.
    mutating func typeNameCall(
        _ token: Token, callee: SyntaxNode, at place: TypeNamePlace, in scope: LocalScope
    ) -> NamedType? {
        let name = text(token)
        let found = global(name)
        if case .typeName(let named)? = found {
            guard place.takes(named) else {
                let hint = named.isScreen && !place.takesAScreen ? ": open it with `navigate.push(\(name)())`" : ""
                report(.wrongCallee, at: callee.span, rule: "8.9.1", found: name,
                       "`\(name)` is \(named.kind), and \(place.taken)\(hint).")
                return nil
            }
            if let resolution = resolution(of: named) {
                model.resolutions[CheckedModel.NodeID(callee, in: tree)] = resolution
            }
            return named
        }
        if found != nil || lookup(name, in: scope) != nil || BuiltInFunctions.arities[name] != nil {
            report(.wrongCallee, at: callee.span, rule: "8.9.1", found: name,
                   "`\(name)` isn't a TypeName, and \(place.taken).")
            return nil
        }
        let names = place.takesAScreen
            ? declared(.screen) + context.vocabulary.nativeScreens.map(\.typeName)
            : context.vocabulary.atoms.map(\.name) + declared(.component)
        reportUnknown(place.unknownCode, name, at: span(token), among: names,
                      place.takesAScreen ? "among the screens" : "among the atoms and components")
        return nil
    }

    /// The parameters of the screen that the name `node` names at `place`, one of 8.9.1's places that take a screen,
    /// as ``typeNameCall(_:callee:at:in:)`` finds it; nil after a report.
    mutating func screen(_ node: SyntaxNode, at place: TypeNamePlace, in scope: LocalScope) -> [CallParameter]? {
        guard let token = node.tokens.first else { return nil }
        switch typeNameCall(token, callee: node, at: place, in: scope) {
        case .screen(let name)?:
            return parameters(of: context.signatures.parameters[name] ?? [])
        case .nativeScreen(let typeName)?:
            return context.vocabulary.nativeScreen(named: typeName)?.parameters.map {
                CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: $0.isRequired,
                              input: $0.input, sink: Self.sink(of: $0))
            }
        default:
            return nil
        }
    }

    /// What the model keeps for a TypeName that names `named` (9.2): a native screen by its 0.1 identifier, and
    /// nothing for a type, which no place of 8.9.1 takes.
    private func resolution(of named: NamedType) -> Resolution? {
        switch named {
        case .screen(let name): .screen(name)
        case .nativeScreen(let typeName): context.vocabulary.nativeScreen(named: typeName).map { .nativeScreen($0.id) }
        case .component(let name): .component(name)
        case .atom(let name): .atom(name)
        case .type: nil
        }
    }

    /// The TypeNames of the project's declarations of `kind`.
    private func declared(_ kind: DeclarationKind) -> [String] {
        context.scope.types.values.filter { $0.kind == kind }.map(\.name)
    }
}
