import NamusSyntax

// Modifiers (spec 8.9.3): their parameters, keyed so a call gives each once, at least one argument where the row
// asks for it, the value of `disabled`, which decides the call it modifies (8.6), and the bounds of the IR that
// step 5 finds (8.12).

extension FileChecker {
    /// The parameters of each modifier of 8.9.3.
    static let modifierParameters: [String: [CallParameter]] = {
        func positional(_ name: String, _ type: StaticType, constant: Bool = false) -> CallParameter {
            CallParameter(name: name, type: type, isPositional: true, isRequired: true,
                          input: constant ? .constant : .value)
        }
        func labelled(_ name: String, _ type: StaticType, constant: Bool = false) -> CallParameter {
            CallParameter(name: name, type: type, isPositional: false, isRequired: false,
                          input: constant ? .constant : .value)
        }
        return [
            "a11y": [labelled("label", .text), labelled("hint", .text), labelled("value", .text),
                     labelled("hidden", .bool), labelled("isHeader", .bool), labelled("combine", .bool),
                     labelled("sortPriority", .integer, constant: true)],
            "disabled": [positional("value", .bool)],
            "fallback": [CallParameter(name: "view", type: nil, isPositional: true, isRequired: true, input: .value,
                                       drawnAt: .fallback)],
            "frame": [labelled("width", .builtInEnumeration(.sizing), constant: true),
                      labelled("height", .builtInEnumeration(.sizing), constant: true),
                      labelled("alignment", .builtInEnumeration(.frameAlignment), constant: true)],
            "id": [positional("value", .string, constant: true)],
            "legibilityScrim": [positional("edge", .builtInEnumeration(.scrimEdge), constant: true)],
            "padding": [positional("spacing", .builtInEnumeration(.spacing), constant: true),
                        labelled("edges", .list(.builtInEnumeration(.paddingEdge)), constant: true)],
            "privacySensitive": [positional("value", .bool, constant: true)],
            "skeleton": [positional("value", .bool)],
            "surface": [positional("role", .builtInEnumeration(.surfaceRole))]
        ]
    }()

    /// The modifiers whose arguments are each optional, of which a call gives at least one (8.9.3).
    private static let atLeastOneArgument: Set<String> = ["a11y", "frame"]

    /// The modifiers of a call (8.9.3). They are keyed: a second one of a name is N1104, at its name.
    /// Gives the value of the `disabled` modifier, with its node, when the call has one and its value is taken.
    mutating func modifiers(
        _ nodes: [SyntaxNode], in scope: LocalScope
    ) -> (typed: Typed, node: SyntaxNode)? {
        var seen: Set<String> = []
        var disabled: (typed: Typed, node: SyntaxNode)?
        for node in nodes {
            guard let name = node.ownTokens.first(where: { $0.kind == .name }) else { continue }
            if !seen.insert(text(name)).inserted {
                report(.givenTwice, at: span(name), rule: "8.9.3", found: text(name), "The call has `.\(text(name))` "
                       + "already: a modifier names one key of its node, so a call gives it once.")
            }
            let given = modifier(node, in: scope)
            if text(name) == "disabled", disabled == nil, let value = given["value"] {
                disabled = (value, node)
            }
        }
        return disabled
    }

    /// A modifier (8.9.3): its name, and its arguments matched to its parameters. One whose row asks for at least
    /// one argument and that has none is N0403 at its `)`. Gives the values its parameters take, by name.
    private mutating func modifier(_ node: SyntaxNode, in scope: LocalScope) -> [String: Typed] {
        guard let name = node.ownTokens.first(where: { $0.kind == .name }) else { return [:] }
        let modifier = text(name)
        if modifier == "componentTokens" {
            reportLater("`componentTokens`", at: span(name))
            return [:]
        }
        guard let parameters = Self.modifierParameters[modifier] else {
            reportUnknown(.unknownModifier, modifier, at: span(name), rule: "8.9.3", among: PropertyTables.modifiers,
                          "among the modifiers")
            return [:]
        }
        let arguments = node.node(.arguments)
        let given = checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                                   closing: arguments?.ownTokens.last.map(span) ?? span(name), in: scope)
        let values = arguments?.nodes.filter { $0.kind == .argument } ?? []
        if Self.atLeastOneArgument.contains(modifier), values.isEmpty, let close = arguments?.ownTokens.last {
            report(.missingProperty, at: span(close), rule: "8.9.3", "`.\(modifier)` takes at least one argument.")
        }
        modifierBounds(modifier, values)
        return given
    }

    /// The bounds of a modifier's values (8.9.3), rules of the IR that step 5 finds (8.12), at the argument's value:
    /// a `sortPriority` from -100 to 100, N0110; `edges` of 1 to 6 cases, N0110, none of them twice, N0109; and an
    /// `id` that is an identifier (0.1 §2), N0109.
    private mutating func modifierBounds(_ modifier: String, _ arguments: [SyntaxNode]) {
        for argument in arguments {
            guard let value = argument.nodes.first else { continue }
            switch (modifier, argument.ownTokens.first.map(text)) {
            case ("a11y", "sortPriority"?):
                guard let number = Bounds.number(value, in: tree), number < -100 || number > 100 else { continue }
                report(.outOfRange, at: value.span, rule: "8.9.3", step: .intermediateRepresentation,
                       "A `sortPriority` is from -100 to 100.")
            case ("padding", "edges"?):
                edges(value)
            case ("id", nil):
                guard let written = plainString(value), !Forms.isIdentifier(written) else { continue }
                report(.invalidFormat, at: value.span, rule: "8.9.3", found: written, step: .intermediateRepresentation,
                       "An `id` is an identifier: lower camel case ASCII letters and digits, 1 to 48 characters.")
            default:
                continue
            }
        }
    }

    /// The `edges` of `padding`: a list literal of 1 to 6 cases, N0110, none of them twice, N0109; a list that breaks
    /// both is N0110 (8.12).
    private mutating func edges(_ list: SyntaxNode) {
        guard list.kind == .listLiteral else { return }
        let edges = list.nodes.map(\.text)
        if edges.isEmpty || edges.count > 6 {
            report(.outOfRange, at: list.span, rule: "8.9.3", step: .intermediateRepresentation,
                   "`edges` holds 1 to 6 cases.")
        } else if Set(edges).count < edges.count {
            report(.invalidFormat, at: list.span, rule: "8.9.3", step: .intermediateRepresentation,
                   "`edges` holds each case once.")
        }
    }
}
