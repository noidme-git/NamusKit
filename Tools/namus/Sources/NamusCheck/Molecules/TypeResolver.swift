import NamusSyntax

/// What a written type names (spec 8.5.2): a built-in type, a record or an enumeration of the project or of the
/// vocabulary, `list<T>`, or `T?`. A name that names no type is N0312, with the candidates of 8.4.3 unless
/// something else declares it; a built-in type with the wrong number of type arguments is N0119; `loadable<T>`
/// anywhere but as the type of a source is N0401 (8.5.1). The types of chapter 10 (D20 to D22, D45) are N1901, and
/// give no type.
///
/// No rule applies inside a construct of chapter 10, and a `loadable<T>` inside another type is never a source's
/// type, so the resolver looks into a type's arguments at most twice, however deeply they nest.
struct TypeResolver: Sendable {
    /// A NamedType as written.
    private struct Written {
        /// The type node.
        let node: SyntaxNode
        /// The last word: the name of the type.
        let word: Token
        /// The name.
        let name: String
        /// Its type arguments.
        let arguments: [SyntaxNode]
    }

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

    /// Whether the place of a type spec takes a mark (8.6).
    enum Marking: Sendable {
        /// A boundary: a record field, a parameter of a screen, a component or an endpoint, an endpoint's result,
        /// or a state. The type ends with a mark.
        case required
        /// Any other place, such as a source, which takes the sensitivity of what it reads. The type has no mark.
        case refused
    }

    /// The type of the type spec `node` (5.5), its mark held to `marking` and kept in `model`. A refinement is
    /// allowed only where `allowsRefinement` says, on a `state` (8.5.3); anywhere else it is D23, and so is `max` on
    /// a list. The type may be `loadable<T>` only where `allowsLoadable` says, on a `source`.
    func resolveSpec(
        _ node: SyntaxNode, in tree: SyntaxTree, marking: Marking, allowsRefinement: Bool = false,
        allowsLoadable: Bool = false, into findings: inout Findings, model: inout CheckedModel
    ) -> StaticType? {
        mark(of: node, marking, in: tree, into: &findings, model: &model)
        let id = CheckedModel.NodeID(node, in: tree)
        guard let expression = node.nodes.first else { return nil }
        let type = resolve(expression, in: tree, allowsLoadable: allowsLoadable, into: &findings)
        if let refinement = node.node(.refinement), let word = refinement.tokens.first,
           !allowsRefinement || (type?.unwrapped.isList == true && tree.text(word) == "max") {
            findings.report(LaterConstructs.diagnostic(tree, tree.span(word), "a refinement anywhere but on a state"))
        }
        if let type { model.types[id] = type }
        return type
    }

    /// The rule of a mark at every boundary (8.6): where `marking` requires one, a type spec with none is N0901 at
    /// the type alone, without a refinement; anywhere else, a mark is N0902 at the mark. A mark is kept in `model`.
    private func mark(
        of node: SyntaxNode, _ marking: Marking, in tree: SyntaxTree, into findings: inout Findings,
        model: inout CheckedModel
    ) {
        let word = node.ownTokens.last
        let mark = Mark(of: node, in: tree)
        switch (marking, mark, word) {
        case (.required, let mark?, _):
            model.marks[CheckedModel.NodeID(node, in: tree)] = mark
        case (.required, nil, _):
            guard let type = node.nodes.first else { return }
            findings.report(Diagnostic(.markRequired, file: tree.source.path, at: .span(type.span), rule: "8.6",
                                       message: "This type crosses a boundary, so it ends with a mark. Add `plain` "
                                           + "or `sensitive` after the type."))
        case (.refused, _?, let word?):
            findings.report(Diagnostic(.markNotTaken, file: tree.source.path, at: .span(tree.span(word)),
                                       rule: "8.6", found: tree.text(word), message: "This place takes the "
                                           + "sensitivity of what it reads. Remove the mark."))
        default:
            break
        }
    }

    /// The type of `node`, a type spec's ``SyntaxKind/type``, ``SyntaxKind/bindingType`` or
    /// ``SyntaxKind/functionType`` node, or nil when it names none; what is wrong is reported into `findings`.
    func resolve(
        _ node: SyntaxNode, in tree: SyntaxTree, allowsLoadable: Bool = false, into findings: inout Findings
    ) -> StaticType? {
        switch node.kind {
        case .type: return named(node, in: tree, allowsLoadable: allowsLoadable, into: &findings)
        case .bindingType, .functionType:
            findings.report(LaterConstructs.diagnostic(
                tree, node.span, node.kind == .bindingType ? "`binding` in a declared type" : "a function type"))
            return nil
        default: return nil
        }
    }

    /// The type a NamedType names.
    private func named(
        _ node: SyntaxNode, in tree: SyntaxTree, allowsLoadable: Bool, into findings: inout Findings
    ) -> StaticType? {
        let words = node.ownTokens.filter { $0.kind == .name }
        guard let word = words.last, let first = words.first else { return nil }
        let name = tree.text(word)
        let arguments = node.node(.typeArguments)?.nodes.filter { $0.kind == .type } ?? []
        if words.count > 1 || Self.laterBuiltIns.contains(name) || (Self.builtIns[name] == nil && !arguments.isEmpty) {
            findings.report(LaterConstructs.diagnostic(tree, tree.span(first), words.count > 1
                ? "a qualified type name" : Self.laterBuiltIns.contains(name) ? "the type `\(name)`"
                : "type arguments on a declared type"))
            return nil
        }
        let written = Written(node: node, word: word, name: name, arguments: arguments)
        guard let base = base(written, allowsLoadable: allowsLoadable, in: tree, into: &findings) else { return nil }
        return Self.isOptional(node, in: tree) ? .optional(base) : base
    }

    /// The type a NamedType names, with its type arguments, before any `?`.
    private func base(
        _ written: Written, allowsLoadable: Bool, in tree: SyntaxTree, into findings: inout Findings
    ) -> StaticType? {
        let name = written.name
        guard let builtIn = Self.builtIns[name] else { return declared(written, in: tree, into: &findings) }
        let expected = if case .simple = builtIn { 0 } else { 1 }
        guard written.arguments.count == expected else {
            findings.report(Diagnostic(
                .invalidType, file: tree.source.path, at: .span(tree.span(written.word)), rule: "8.5.2", found: name,
                message: expected == 0 ? "`\(name)` takes no type arguments." : "`\(name)` takes one type "
                    + "argument, the type of its elements: `\(name)<string>`."
            ))
            return nil
        }
        switch builtIn {
        case .simple(let type):
            return type
        case .list:
            let element = written.arguments[0]
            if Self.isOptional(element, in: tree) || Self.isList(element, in: tree) {
                findings.report(LaterConstructs.diagnostic(tree, written.node.span,
                                                           "a list of lists or of optional values"))
                return nil
            }
            return resolve(element, in: tree, into: &findings).map(StaticType.list)
        case .loadable:
            guard allowsLoadable else {
                findings.report(Diagnostic(
                    .typeMismatch, file: tree.source.path, at: .span(written.node.span), rule: "8.5.1", found: name,
                    message: "`loadable<T>` is only the type of a source: the phase of its value."
                ))
                return nil
            }
            return resolve(written.arguments[0], in: tree, into: &findings).map(StaticType.loadable)
        }
    }

    /// The record or enumeration a name of the project or of the vocabulary names; N0312 when it names none.
    private func declared(_ written: Written, in tree: SyntaxTree, into findings: inout Findings) -> StaticType? {
        let name = written.name
        if let declared = scope.type(name, in: tree.source.path),
           declared.kind == .record || declared.kind == .enumeration {
            return declared.kind == .record ? .record(name) : .enumeration(name)
        }
        if vocabulary.records.contains(where: { $0.name == name }) { return .record(name) }
        if vocabulary.enumerations.contains(where: { $0.name == name }) { return .enumeration(name) }
        findings.report(unknown(name, at: written.word, in: tree))
        return nil
    }

    /// Whether the type node `node` ends in `?`.
    private static func isOptional(_ node: SyntaxNode, in tree: SyntaxTree) -> Bool {
        node.kind == .type && node.ownTokens.last.map { $0.kind == .punctuator(.questionMark) } == true
    }

    /// Whether the type node `node` is written `list<…>`.
    private static func isList(_ node: SyntaxNode, in tree: SyntaxTree) -> Bool {
        let words = node.ownTokens.filter { $0.kind == .name }
        return node.kind == .type && words.count == 1 && words.first.map(tree.text) == "list"
    }

    /// N0312 about `name`: with no candidates when something else declares it (7.5), and with the types otherwise.
    /// Another file's own type is no candidate, and the message names that file (8.4.1).
    private func unknown(_ name: String, at word: Token, in tree: SyntaxTree) -> Diagnostic {
        let span = tree.span(word)
        let candidates = Candidates(for: name, among: typeNames(in: tree.source.path))
        if let message = scope.ownTypeMessage(name, in: tree.source.path) {
            return Diagnostic(.unknownType, file: tree.source.path, at: .span(span), rule: "8.4.1", found: name,
                              candidates: candidates.names, message: message)
        }
        if let what = whatElse(name) {
            return Diagnostic(.unknownType, file: tree.source.path, at: .span(span), rule: "8.5.2", found: name,
                              message: "`\(name)` is \(what), not a type.")
        }
        return Diagnostic(
            .unknownType, file: tree.source.path, at: .span(span), rule: "8.5.2", found: name,
            candidates: candidates.names,
            message: candidates.message("Nothing is named `\(name)` where a type is written.")
        )
    }

    /// The names a type can be written with in the file at `path` (8.4.3): the names of 4.10.5 other than `map`
    /// and `result`, and the records and enumerations of the project that the file sees and of the vocabulary.
    func typeNames(in path: String) -> [String] {
        Array(Self.builtIns.keys)
            + scope.types.values.filter { declared in
                (declared.kind == .record || declared.kind == .enumeration) && scope.sees(declared.name, in: path)
            }.map(\.name)
            + vocabulary.records.map(\.name) + vocabulary.enumerations.map(\.name)
    }

    /// What declares `name` when it isn't a type: a screen, a component, an atom, a native screen or the app.
    private func whatElse(_ name: String) -> String? {
        if let declared = scope.types[name] {
            return declared.kind == .screen ? "a screen" : "a component"
        }
        if vocabulary.atoms.contains(where: { $0.name == name }) { return "an atom of the vocabulary" }
        if vocabulary.nativeScreen(named: name) != nil { return "a native screen" }
        if scope.app?.name == name { return "the app" }
        return nil
    }
}
