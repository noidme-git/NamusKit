import NamusSyntax

/// Checks each declaration of a project (steps 2 and 3 of 8.1): what each written type names (8.5.2), and the
/// model lowering reads. A file with a reading error isn't checked: it reports that error alone (2.3).
struct DeclarationChecker {
    /// The project's declarations.
    let scope: ProjectScope
    /// The host's vocabulary.
    let vocabulary: Vocabulary
    /// What written types name.
    let types: TypeResolver
    /// What the check found out, for lowering.
    private(set) var model = CheckedModel()

    init(scope: ProjectScope, vocabulary: Vocabulary) {
        self.scope = scope
        self.vocabulary = vocabulary
        types = TypeResolver(scope: scope, vocabulary: vocabulary)
    }

    /// Checks every declaration of `project`'s readable files.
    mutating func check(_ project: ReadProject, into findings: inout Findings) {
        for tree in project.sources where tree.firstError == nil {
            for declaration in tree.root.declarations {
                check(declaration, in: tree, into: &findings)
            }
        }
    }

    /// Checks one declaration.
    private mutating func check(_ declaration: SyntaxNode, in tree: SyntaxTree, into findings: inout Findings) {
        for parameter in declaration.node(.parameters)?.nodes ?? [] where parameter.kind == .parameter {
            typeSpec(parameter.node(.typeSpec), in: tree, into: &findings)
        }
        if declaration.kind == .endpointDeclaration {
            typeSpec(declaration.node(.typeSpec), in: tree, into: &findings)
        }
        for field in declaration.node(.fieldBlock)?.nodes ?? [] where field.kind == .field {
            typeSpec(field.node(.typeSpec), in: tree, into: &findings)
        }
        for member in declaration.node(.memberBlock)?.nodes ?? []
        where [.stateMember, .sourceMember, .derivedMember].contains(member.kind) {
            typeSpec(member.node(.typeSpec), in: tree, into: &findings)
        }
    }

    /// Resolves the type of a type spec and keeps it, with its mark, in the model.
    @discardableResult
    private mutating func typeSpec(
        _ node: SyntaxNode?, in tree: SyntaxTree, into findings: inout Findings
    ) -> StaticType? {
        guard let node, let expression = node.nodes.first else { return nil }
        let id = CheckedModel.NodeID(node, in: tree)
        switch node.ownTokens.last.map(tree.text) {
        case "plain": model.marks[id] = .plain
        case "sensitive": model.marks[id] = .sensitive
        default: break
        }
        guard let type = types.resolve(expression, in: tree, into: &findings) else { return nil }
        model.types[id] = type
        return type
    }
}
