import NamusSyntax

/// What a written type names (spec 8.5.2): a built-in type, a record or an enumeration of the project or of the
/// vocabulary, `list<T>`, or `T?`. A name that names no type is N0312, with the candidates of 8.4.3 unless
/// something else declares it; a built-in type with the wrong number of type arguments is N0119. The types of
/// chapter 10 (D20 to D22, D45) are N1901, and give no type.
struct TypeResolver: Sendable {
    /// A name of 4.10.5 that is a type in M1: a type of its own, or one that takes the type of its elements.
    private enum BuiltIn {
        case simple(StaticType)
        case list
        case loadable
    }

    /// The names of 4.10.5 that are types in M1.
    private static let builtIns: [String: BuiltIn] = [
        "bool": .simple(.bool), "date": .simple(.date), "decimal": .simple(.decimal),
        "duration": .simple(.duration), "id": .simple(.id), "image": .simple(.image), "integer": .simple(.integer),
        "list": .list, "loadable": .loadable, "money": .simple(.money), "number": .simple(.number),
        "string": .simple(.string), "text": .simple(.text)
    ]
    /// The names of 4.10.5 that chapter 10 gives a meaning later (D22).
    private static let laterBuiltIns: Set<String> = ["map", "result"]

    /// The project's declarations.
    let scope: ProjectScope
    /// The host's vocabulary.
    let vocabulary: Vocabulary

    /// The type of `node`, a type spec's ``SyntaxKind/type``, ``SyntaxKind/bindingType`` or
    /// ``SyntaxKind/functionType`` node, or nil when it names none; what is wrong is reported into `findings`.
    func resolve(_ node: SyntaxNode, in tree: SyntaxTree, into findings: inout Findings) -> StaticType? {
        switch node.kind {
        case .type: return named(node, in: tree, into: &findings)
        case .bindingType, .functionType:
            findings.report(LaterConstructs.diagnostic(
                tree, node.span, node.kind == .bindingType ? "`binding` in a declared type" : "a function type"))
            return nil
        default: return nil
        }
    }

    /// The type a NamedType names.
    private func named(_ node: SyntaxNode, in tree: SyntaxTree, into findings: inout Findings) -> StaticType? {
        let words = node.ownTokens.filter { $0.kind == .name }
        guard let word = words.last, let first = words.first else { return nil }
        let name = tree.text(word)
        let arguments = node.node(.typeArguments)?.nodes.filter { $0.kind == .type } ?? []
        let isOptional = node.ownTokens.last.map { $0.kind == .punctuator(.questionMark) } ?? false
        if words.count > 1 || Self.laterBuiltIns.contains(name) || (Self.builtIns[name] == nil && !arguments.isEmpty) {
            findings.report(LaterConstructs.diagnostic(tree, tree.span(first), words.count > 1
                ? "a qualified type name" : Self.laterBuiltIns.contains(name) ? "the type `\(name)`"
                : "type arguments on a declared type"))
            return nil
        }
        guard let base = base(name, at: word, arguments: arguments, of: node, in: tree, into: &findings) else {
            return nil
        }
        return isOptional ? .optional(base) : base
    }

    /// The type `name` names, with its type arguments, before any `?`.
    private func base(
        _ name: String, at word: Token, arguments: [SyntaxNode], of node: SyntaxNode, in tree: SyntaxTree,
        into findings: inout Findings
    ) -> StaticType? {
        if let builtIn = Self.builtIns[name] {
            let expected = if case .simple = builtIn { 0 } else { 1 }
            guard arguments.count == expected else {
                findings.report(Diagnostic(
                    .invalidType, file: tree.source.path, at: .span(tree.span(word)), rule: "8.5.2", found: name,
                    message: expected == 0 ? "`\(name)` takes no type arguments." : "`\(name)` takes one type "
                        + "argument, the type of its elements: `\(name)<string>`."
                ))
                return nil
            }
            if case .simple(let type) = builtIn { return type }
            guard let element = resolve(arguments[0], in: tree, into: &findings) else { return nil }
            guard case .list = builtIn else { return .loadable(element) }
            if element.isOptional || element.isList {
                findings.report(LaterConstructs.diagnostic(tree, node.span, "a list of lists or of optional values"))
                return nil
            }
            return .list(element)
        }
        if let declared = scope.types[name], declared.kind == .record || declared.kind == .enumeration {
            return declared.kind == .record ? .record(name) : .enumeration(name)
        }
        if vocabulary.records.contains(where: { $0.name == name }) { return .record(name) }
        if vocabulary.enumerations.contains(where: { $0.name == name }) { return .enumeration(name) }
        findings.report(unknown(name, at: word, in: tree))
        return nil
    }

    /// N0312 about `name`: with no candidates when something else declares it (7.5), and with the types otherwise.
    private func unknown(_ name: String, at word: Token, in tree: SyntaxTree) -> Diagnostic {
        let span = tree.span(word)
        if let what = whatElse(name) {
            return Diagnostic(.unknownType, file: tree.source.path, at: .span(span), rule: "8.5.2", found: name,
                              message: "`\(name)` is \(what), not a type.")
        }
        let candidates = Candidates(for: name, among: typeNames)
        return Diagnostic(
            .unknownType, file: tree.source.path, at: .span(span), rule: "8.5.2", found: name,
            candidates: candidates.names,
            message: "Nothing is named `\(name)` where a type is written. " + (candidates.ending ?? "")
        )
    }

    /// The names a type can be written with (8.4.3): the names of 4.10.5 other than `map` and `result`, and the
    /// records and enumerations of the project and of the vocabulary.
    var typeNames: [String] {
        Array(Self.builtIns.keys)
            + scope.types.values.filter { $0.kind == .record || $0.kind == .enumeration }.map(\.name)
            + vocabulary.records.map(\.name) + vocabulary.enumerations.map(\.name)
    }

    /// What declares `name` when it isn't a type: a screen, a component, an atom, a native screen or the app.
    private func whatElse(_ name: String) -> String? {
        if let declared = scope.types[name] {
            return declared.kind == .screen ? "a screen" : "a component"
        }
        if vocabulary.atoms.contains(where: { $0.name == name }) { return "an atom of the vocabulary" }
        if vocabulary.nativeScreens.contains(where: { $0.id == name }) { return "a native screen" }
        if scope.app?.name == name { return "the app" }
        return nil
    }
}
