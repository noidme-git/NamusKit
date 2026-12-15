import NamusSyntax

/// Reads the signatures of a project's declarations (spec 8.4.1, 8.5.2) before any body is checked: the types of
/// parameters, fields, endpoints and the manifest's states, each resolved once, with what is wrong reported. The
/// parts of a signature that chapter 10 defines later are N1901, and hold no names.
struct SignatureReading {
    /// The project's declarations.
    let scope: ProjectScope
    /// The host's vocabulary.
    let vocabulary: Vocabulary
    /// What written types name.
    let types: TypeResolver

    /// Reads the signatures of `project`.
    func read(
        _ project: ReadProject, into findings: inout Findings, model: inout CheckedModel
    ) -> Signatures {
        var signatures = Signatures()
        for enumeration in vocabulary.enumerations { signatures.cases[enumeration.name] = enumeration.cases }
        for record in vocabulary.records {
            signatures.fields[record.name] = record.fields.map {
                Symbol($0.name, .field($0.name), type: $0.type, at: nil)
            }
        }
        for declared in scope.types.values.sorted(by: { $0.name < $1.name }) {
            let readable = declared.tree.firstError == nil
            switch declared.kind {
            case .screen, .component:
                signatures.parameters[declared.name] = parameters(of: declared, readable, &findings, &model)
            case .record:
                signatures.fields[declared.name] = fields(of: declared, readable, &findings, &model)
            case .enumeration:
                signatures.cases[declared.name] = cases(of: declared, readable, &findings)
            default:
                break
            }
        }
        for library in scope.libraries.values {
            signatures.endpoints[library.base] = endpoints(of: library, &findings, &model)
        }
        if let app = scope.app { manifest(app, into: &signatures, &findings, &model) }
        resources(project, into: &signatures)
        return signatures
    }

    /// The parameters of a screen or a component.
    private func parameters(
        of declared: Declared, _ readable: Bool, _ findings: inout Findings, _ model: inout CheckedModel
    ) -> [Symbol] {
        let tree = declared.tree
        if let typeParameters = declared.node.node(.typeParameters), readable, let open = typeParameters.tokens.first {
            findings.report(LaterConstructs.diagnostic(tree, tree.span(open), "type parameters"))
        }
        var symbols: [Symbol] = []
        for parameter in declared.node.node(.parameters)?.nodes ?? [] {
            guard let name = parameter.ownTokens.first else { continue }
            guard parameter.kind == .parameter else {
                if readable { findings.report(LaterConstructs.diagnostic(tree, parameter.span, "slot parameters")) }
                continue
            }
            var type = readable ? typeSpec(parameter.node(.typeSpec), in: tree, &findings, &model) : nil
            if readable, let equals = parameter.ownTokens.first(where: { $0.kind == .punctuator(.equals) }) {
                findings.report(LaterConstructs.diagnostic(tree, tree.span(equals), "a parameter's default value"))
            }
            if readable, declared.kind == .component, type == .text, let spec = parameter.node(.typeSpec)?.nodes.first {
                findings.report(LaterConstructs.diagnostic(tree, spec.span, "a component parameter of type `text`"))
                type = nil
            }
            symbols.append(Symbol(tree.text(name), .parameter(tree.text(name)), type: type, at: tree.span(name)))
        }
        return symbols
    }

    /// The fields of a record.
    private func fields(
        of declared: Declared, _ readable: Bool, _ findings: inout Findings, _ model: inout CheckedModel
    ) -> [Symbol] {
        let tree = declared.tree
        if let typeParameters = declared.node.node(.typeParameters), readable, let open = typeParameters.tokens.first {
            findings.report(LaterConstructs.diagnostic(tree, tree.span(open), "type parameters"))
        }
        let fields = declared.node.node(.fieldBlock)?.nodes.filter { $0.kind == .field } ?? []
        if readable { reportCount(fields.count, of: declared, "fields", &findings) }
        let symbols = fields.compactMap { field -> Symbol? in
            guard let name = field.ownTokens.first else { return nil }
            let type = readable ? typeSpec(field.node(.typeSpec), in: tree, &findings, &model) : nil
            return Symbol(tree.text(name), .field(tree.text(name)), type: type, at: tree.span(name))
        }
        if readable { reportDuplicates(symbols, in: tree, &findings) }
        return symbols
    }

    /// The cases of an enumeration. A case with a payload is D9.
    private func cases(of declared: Declared, _ readable: Bool, _ findings: inout Findings) -> [String] {
        let tree = declared.tree
        if let typeParameters = declared.node.node(.typeParameters), readable, let open = typeParameters.tokens.first {
            findings.report(LaterConstructs.diagnostic(tree, tree.span(open), "type parameters"))
        }
        let cases = declared.node.node(.caseBlock)?.nodes.filter { $0.kind == .enumCase } ?? []
        if readable { reportCount(cases.count, of: declared, "cases", &findings) }
        let names = cases.compactMap { enumCase -> Symbol? in
            if readable, let payload = enumCase.node(.payloadFields), let open = payload.tokens.first {
                findings.report(LaterConstructs.diagnostic(tree, tree.span(open), "a case with a payload"))
            }
            guard let name = enumCase.ownTokens.dropFirst().first else { return nil }
            return Symbol(tree.text(name), .enumerationCase(tree.text(name)), type: nil, at: tree.span(name))
        }
        if readable { reportDuplicates(names, in: tree, &findings) }
        return names.map(\.name)
    }

    /// The rule of fields and cases (8.8.4): a record has 1 to 64 fields and an enumeration 1 to 64 cases, as the
    /// 0.1 shapes bound them; every one written counts, a case with a payload included. Outside, N0110 at the name.
    private func reportCount(_ count: Int, of declared: Declared, _ what: String, _ findings: inout Findings) {
        let bounds = 1...64
        guard !bounds.contains(count), let name = declared.node.declaredName(in: declared.tree) else { return }
        let tree = declared.tree
        findings.report(Diagnostic(.outOfRange, file: tree.source.path, at: .span(tree.span(name)), rule: "8.8.4",
                                   found: tree.text(name), message: "`\(tree.text(name))` has \(count) \(what); it "
                                       + "has 1 to 64."))
    }

    /// The endpoints of a library file.
    private func endpoints(
        of library: LibraryFile, _ findings: inout Findings, _ model: inout CheckedModel
    ) -> [String: EndpointSignature] {
        let tree = library.tree
        let readable = tree.firstError == nil
        var endpoints: [String: EndpointSignature] = [:]
        for declared in library.members.values where declared.kind == .endpoint {
            var parameters: [Symbol] = []
            for parameter in declared.node.node(.parameters)?.nodes ?? [] where parameter.kind == .parameter {
                guard let name = parameter.ownTokens.first else { continue }
                let type = readable ? typeSpec(parameter.node(.typeSpec), in: tree, &findings, &model) : nil
                parameters.append(Symbol(tree.text(name), .parameter(tree.text(name)), type: type, at: tree.span(name)))
            }
            let result = readable ? typeSpec(declared.node.node(.typeSpec), in: tree, &findings, &model) : nil
            let properties = declared.node.node(.propertyBlock)?.nodes.filter { $0.kind == .property } ?? []
            let kind = declared.node.endpointKind(in: tree)
            let method = properties.first { $0.tokens.first.map(tree.text) == "method" }?.nodes.last
                .flatMap { $0.kind == .implicitMemberExpression ? $0.ownTokens.last.map(tree.text) : nil }
            endpoints[declared.name] = EndpointSignature(parameters: parameters, result: result, kind: kind,
                                                         method: method)
        }
        return endpoints
    }

    /// The manifest's states and entries.
    private func manifest(
        _ app: Declared, into signatures: inout Signatures, _ findings: inout Findings, _ model: inout CheckedModel
    ) {
        let tree = app.tree
        let readable = tree.firstError == nil
        for member in app.node.node(.memberBlock)?.nodes ?? [] {
            switch member.kind {
            case .stateMember:
                let words: Set<String> = ["persist", "state"]
                guard let name = member.ownTokens.first(where: { $0.kind == .name && !words.contains(tree.text($0)) })
                else { continue }
                let type = readable
                    ? typeSpec(member.node(.typeSpec), in: tree, allowsRefinement: true, &findings, &model) : nil
                if let refinement = member.node(.typeSpec)?.node(.refinement),
                   case .success(let bounds)? = Bounds.reading(refinement, of: type, in: tree) {
                    signatures.appStateBounds[tree.text(name)] = bounds
                }
                signatures.appStates.append(Symbol(tree.text(name), .appState(tree.text(name)), type: type,
                                                   at: tree.span(name)))
            case .entry:
                let own = member.ownTokens
                guard own.count >= 2, let word = EntryWord(rawValue: tree.text(own[0])) else { continue }
                signatures.entries[word, default: []].append(tree.text(own[1]))
            case .property:
                localeProperty(member, in: tree, into: &signatures)
            case .clause where MemberTable.kind(of: member, in: tree) == .needs:
                for name in member.nodes where name.kind == .qualifiedName {
                    signatures.needs.insert(name.qualifiedName(in: tree))
                }
            default:
                break
            }
        }
    }

    /// The manifest's `locales` or `sourceLocale`, when `property` is one of them, each a plain string.
    private func localeProperty(_ property: SyntaxNode, in tree: SyntaxTree, into signatures: inout Signatures) {
        func plain(_ node: SyntaxNode?) -> String? {
            guard let node, node.kind == .literalExpression, let token = node.tokens.first else { return nil }
            return tree.value(ofString: token)?.plainText
        }
        switch property.ownTokens.first.map(tree.text) {
        case "locales"?:
            signatures.locales = property.nodes.last?.nodes.compactMap(plain) ?? []
        case "sourceLocale"?:
            signatures.sourceLocale = plain(property.nodes.last)
        default:
            break
        }
    }

    /// The theme files, the settings file's values and the catalog.
    private func resources(_ project: ReadProject, into signatures: inout Signatures) {
        signatures.themes = project.resources.compactMap { file in
            guard file.path.hasPrefix("themes/"), file.path.hasSuffix(".namus.json") else { return nil }
            return String(file.path.dropFirst("themes/".count).dropLast(".namus.json".count))
        }
        let layout = ProjectLayout(manifest: project.manifest)
        if case .named(let name) = layout.settings,
           let file = project.resources.first(where: { $0.path == name + ".namus.json" }) {
            signatures.settings = SettingsValues.read(file.bytes)
        }
        if case .named(let name) = layout.stringTable,
           let file = project.resources.first(where: { $0.path == name + ".xcstrings" }) {
            signatures.catalog = Catalog.read(file.bytes)
        }
    }

    /// Resolves the type of a type spec once, and keeps it and its mark in the model. Each of these is a boundary,
    /// whose type takes a mark (8.6). Only a state's may have a refinement (8.5.3).
    private func typeSpec(
        _ node: SyntaxNode?, in tree: SyntaxTree, allowsRefinement: Bool = false, _ findings: inout Findings,
        _ model: inout CheckedModel
    ) -> StaticType? {
        guard let node else { return nil }
        return types.resolveSpec(node, in: tree, marking: .required, allowsRefinement: allowsRefinement,
                                 into: &findings, model: &model)
    }

    /// N0318 for each symbol whose name an earlier one of the same scope has (8.4.4). The check of each body reports
    /// those of the scopes it builds; this reports those of a record's fields and an enumeration's cases.
    func reportDuplicates(_ symbols: [Symbol], in tree: SyntaxTree, _ findings: inout Findings) {
        var seen: Set<String> = []
        for symbol in symbols {
            if !seen.insert(symbol.name).inserted, let span = symbol.declaredAt {
                findings.report(Diagnostic(.duplicateName, file: tree.source.path, at: .span(span), rule: "8.4.4",
                                           found: symbol.name, message: "The scope has `\(symbol.name)` already."))
            }
        }
    }
}
