import NamusSyntax

// The manifest (spec 8.8.1): its properties and states, its entries, and the rules of an edition, of one
// navigation, of the source locale and of `needs`.

extension FileChecker {
    /// The manifest: its properties, states and entries, and the rules of 8.8.1 about them.
    mutating func manifest(_ node: SyntaxNode) {
        declare(context.signatures.appStates)
        let scope = LocalScope()
        let members = node.node(.memberBlock)?.nodes ?? []
        let given = properties(members, table: PropertyTables.manifest, what: "the manifest", in: scope)
        for member in members {
            switch member.kind {
            case .stateMember:
                if let symbol = declaredSymbol(of: member) { stateValue(member, symbol, in: scope) }
                notSensitiveIfPersisted(member)
            case .entry:
                entry(member, in: scope)
            default:
                break
            }
        }
        let entries = members.filter { $0.kind == .entry }
        let needs = members.filter { MemberTable.kind(of: $0, in: tree) == .needs }
        entriesOnce(entries)
        needsOnce(needs)
        sourceLocaleListed(given)
        manifestBounds(given, entries: entries, needs: needs, appName: node.declaredName(in: tree))
        guard let name = node.declaredName(in: tree) else { return }
        requireProperties(PropertyTables.manifest.required, of: given, at: span(name), rule: "8.8.1",
                          what: "the manifest")
        edition(given, at: span(name))
        navigation(given, tabs: entries.filter { $0.ownTokens.first.map(text) == EntryWord.tab.rawValue },
                   at: span(name))
    }

    /// The rule of an edition: a manifest with no `edition` is N1101 at the app's name, and an `edition` other than
    /// `1` is N1102 at the value. There is no default (2.5).
    private mutating func edition(_ given: GivenProperties, at name: SourceSpan) {
        guard let value = given.value("edition") else {
            report(.missingEdition, at: name, rule: "8.8.1", "The manifest has no `edition`. Add `edition: 1`.")
            return
        }
        guard let number = Bounds.number(value, in: tree), number != 1 else { return }
        report(.unsupportedEdition, at: value.span, rule: "8.8.1", found: value.text,
               "This compiler implements edition 1 only.")
    }

    /// The rule of one navigation: a manifest has a `root` or `tab` entries. Both are N1109 at the first token of
    /// whichever comes second: the name `root`, or the word `tab` of the first entry. Neither is N0403 at the app's
    /// name.
    private mutating func navigation(_ given: GivenProperties, tabs: [SyntaxNode], at name: SourceSpan) {
        switch (given.node("root"), tabs.first) {
        case (nil, nil):
            report(.missingProperty, at: name, rule: "8.8.1", found: "root",
                   "The manifest has neither a `root` nor `tab` entries. Add one of them.")
        case (let root?, let tab?):
            let second = root.span.start < tab.span.start ? tab : root
            guard let first = second.tokens.first else { return }
            report(.exclusiveProperties, at: span(first), rule: "8.8.1", found: text(first), "A manifest has a "
                   + "`root` or `tab` entries, not both. Keep one.")
        default:
            break
        }
    }

    /// The rule that the source locale is listed: a `locales` that doesn't hold the value of `sourceLocale` is
    /// N0109 at the list literal, an error of step 3.
    private mutating func sourceLocaleListed(_ given: GivenProperties) {
        guard let list = given.value("locales"), list.kind == .listLiteral,
              let source = given.value("sourceLocale").flatMap(plainString) else { return }
        let locales = list.nodes.compactMap(plainString)
        guard locales.count == list.nodes.count, !locales.contains(source) else { return }
        report(.invalidFormat, at: list.span, rule: "8.8.1",
               "`locales` doesn't hold the source locale, \"\(source)\". Add it.")
    }

    /// A capability named twice in `needs` is N0109 at the second, an error of step 3: the list lowers to
    /// `capabilities`, whose elements differ (11.10).
    private mutating func needsOnce(_ clauses: [SyntaxNode]) {
        var seen: Set<String> = []
        for clause in clauses {
            for name in clause.nodes where name.kind == .qualifiedName {
                let written = name.qualifiedName(in: tree)
                if !seen.insert(written).inserted {
                    report(.invalidFormat, at: name.span, rule: "8.8.1", found: written,
                           "`needs` names `\(written)` already. Remove one.")
                }
            }
        }
    }

    /// Two entries of one word with the same name are N0318, at the second one's name.
    private mutating func entriesOnce(_ entries: [SyntaxNode]) {
        var seen: Set<String> = []
        for entry in entries {
            let own = entry.ownTokens
            guard own.count >= 2 else { continue }
            if !seen.insert(text(own[0]) + " " + text(own[1])).inserted {
                report(.duplicateName, at: span(own[1]), rule: "8.8.1", found: text(own[1]),
                       "The manifest has a `\(text(own[0]))` entry named \(text(own[1])) already.")
            }
        }
    }

    /// A manifest's entry: the properties of its word's table, the required ones included. A link's `url` sees the
    /// keys of its `params`, which it requires when it has an interpolation.
    private mutating func entry(_ node: SyntaxNode, in scope: LocalScope) {
        let own = node.ownTokens
        guard own.count >= 2, let table = PropertyTables.entries[text(own[0])] else { return }
        let word = text(own[0])
        let nodes = node.node(.propertyBlock)?.nodes ?? []
        let inner = word == EntryWord.link.rawValue ? scope.adding(linkParameters(nodes)) : scope
        let given = properties(nodes, table: table, what: "a `\(word)` entry", in: inner)
        requireProperties(table.required, of: given, at: span(own[1]), rule: "8.8.1", what: "this `\(word)` entry")
        if word == "deepLink" {
            deepLinkPattern(own[1], screen: given.value("screen"))
        }
        if word == EntryWord.link.rawValue, given.node("params") == nil,
           let url = given.value("url").flatMap(stringToken), let value = tree.value(ofString: url),
           value.plainText == nil {
            report(.missingProperty, at: span(own[1]), rule: "8.8.1", found: "params", "The link's `url` has an "
                   + "interpolation, so the link has `params`, which gives each one's kind.")
        }
    }

    /// A deep link's pattern, the string literal `token`, whose interpolations each name a parameter of the link's
    /// `screen` (8.8.1), the screen its check kept in the model: another is N0407, with the parameters as candidates.
    /// At step 5, a pattern that names one twice, names one whose type has no place in a URL, or leaves out one that
    /// isn't optional is N0607 at the pattern (8.12), as 0.1 §9 holds a deep link.
    private mutating func deepLinkPattern(_ token: Token, screen: SyntaxNode?) {
        guard let screen, case .screen(let name)? = model.resolutions[CheckedModel.NodeID(screen, in: tree)],
              let value = tree.value(ofString: token) else { return }
        let parameters = parameters(of: context.signatures.parameters[name] ?? [])
        var named: [CallParameter] = []
        for case .interpolation(let path, let range) in value.parts {
            guard let parameter = parameters.first(where: { $0.name == path }) else {
                reportUnknown(.unknownName, path, at: tree.source.span(range), rule: "8.8.1",
                              among: parameters.map(\.name), "among the parameters of `\(name)`")
                return
            }
            named.append(parameter)
        }
        let names = Set(named.map(\.name))
        let covers = parameters.allSatisfy { $0.type?.isOptional == true || names.contains($0.name) }
        guard names.count < named.count || !named.allSatisfy({ $0.type.map(Self.fitsAURL) == true }) || !covers
        else { return }
        report(.deepLinkParameters, at: span(token), rule: "8.12", step: .intermediateRepresentation,
               "A deep link's pattern names each parameter of `\(name)` that isn't optional, once, and only those "
               + "whose type has a place in a URL.")
    }

    /// Whether a value of `type` has a place in a deep link's URL, as 0.1 §9 says: a scalar, or a record or an
    /// enumeration by its name, optional or not.
    private static func fitsAURL(_ type: StaticType) -> Bool {
        switch type {
        case .optional(let wrapped): fitsAURL(wrapped)
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .record, .enumeration,
             .builtInEnumeration: true
        default: false
        }
    }

    /// State kept between runs is never sensitive (0.1 §6): a `persist state` marked `sensitive` is N0507 at
    /// `persist`, found at step 5 (8.12).
    private mutating func notSensitiveIfPersisted(_ member: SyntaxNode) {
        guard let persist = member.ownTokens.first, text(persist) == "persist",
              member.node(.typeSpec).flatMap({ Mark(of: $0, in: tree) }) == .sensitive else { return }
        report(.sensitivePersisted, at: span(persist), rule: "8.12", step: .intermediateRepresentation,
               "State kept between runs is never sensitive. Mark it `plain`, or leave out `persist`.")
    }

    /// The parameters a link's `params` gives it: one for each key, an `id` or a `string` as its case says.
    private func linkParameters(_ properties: [SyntaxNode]) -> [Symbol] {
        guard let params = properties.last(where: { $0.ownTokens.first.map(text) == "params" })?.nodes.last,
              params.kind == .mapLiteral else { return [] }
        return params.nodes.compactMap { entry in
            guard entry.kind == .mapEntry, let key = entry.nodes.first, let name = plainString(key) else { return nil }
            let type: StaticType = entry.nodes.last?.tokens.last.map(text) == "id" ? .id : .string
            return Symbol(name, .parameter(name), type: type, at: key.span)
        }
    }
}
