import NamusSyntax

// `match` in a view (spec 8.10.5): over a source's phases, or over a value of an enumeration. Every case is
// matched by exactly one arm, an open enumeration's `match` ends with `case _`, and a pattern names a payload only
// where its case has one and its arm has one pattern.

extension FileChecker {
    /// What a `match` matches: the cases of its value's type, the payload of each that has one, and whether the
    /// enumeration is open (G8), so that a later revision or vocabulary may add cases.
    private struct Matched {
        /// The cases, in order.
        let cases: [String]
        /// The type of each case's payload.
        let payloads: [String: StaticType]
        /// Whether the enumeration is open: a built-in one, or one of the vocabulary.
        let isOpen: Bool
        /// The source whose phases are matched, if they are a source's.
        var source: String?
    }

    /// `match` in a view: each arm's patterns, the names they give, and its view; then whether every case is
    /// matched. A case no arm matches, or an open enumeration with no `case _`, is N1202 at `match`. A sensitive
    /// value, or the phase of a sensitive source, decides each arm (8.6); the result a sensitive source's `.loaded`
    /// arm names is sensitive, and its `.failed` error kind is a status value.
    mutating func matchView(_ node: SyntaxNode, in scope: LocalScope) {
        guard let subject = node.nodes.first, let typed = value(subject, in: scope) else { return }
        guard let matched = matched(typed) else {
            _ = mismatch(subject, "a source or a value of an enumeration", rule: "8.10.5")
            return
        }
        let isSource = isSourceMatch(node)
        let decided = deciding(scope, by: typed, at: subject)
        var seen: Set<String> = []
        var hasWildcard = false
        for arm in Self.arms(of: node) {
            let patterns = arm.nodes.filter { $0.kind == .pattern }
            var symbols: [Symbol] = []
            for pattern in patterns {
                if var symbol = self.pattern(pattern, of: matched, alone: patterns.count == 1, seen: &seen,
                                             afterWildcard: &hasWildcard) {
                    let isResult = isSource && pattern.ownTokens.first { $0.kind == .name }.map(text) == "loaded"
                    symbol.sensitivity = isResult && typed.sensitivity.isSensitive ? .carried : typed.sensitivity
                    symbols.append(symbol)
                }
            }
            let inner = introducing(symbols, into: decided)
            viewBlock(arm.node(.armBody), in: inner)
            reportUnread(symbols, readIn: arm.nodes)
            if isSource, let body = arm.node(.armBody), !Self.isEmptyArm(body),
               let arrow = arm.ownTokens.first(where: { $0.kind == .punctuator(.fatArrow) }) {
                oneView(body.nodes, opening: span(arrow))
            }
        }
        guard !hasWildcard, let keyword = node.tokens.first else { return }
        let missing = matched.cases.filter { !seen.contains($0) }
        if !missing.isEmpty {
            report(.missingCase, at: span(keyword), rule: "8.10.5", "No arm matches "
                   + missing.map { "`.\($0)`" }.joined(separator: ", ") + ". Add an arm for each, or `case _`.")
        } else if matched.isOpen {
            report(.missingCase, at: span(keyword), rule: "8.10.5", "This enumeration may gain cases, so the match "
                   + "ends with `case _`.")
        }
    }

    /// The cases of `typed`, or nil when it is neither a source's value nor of an enumeration.
    private func matched(_ typed: Typed) -> Matched? {
        switch typed.type {
        case .loadable(let element)?:
            guard let source = typed.source else { return nil }
            return Matched(cases: ["loading", "empty", "failed", "loaded"],
                           payloads: ["loaded": element, "failed": .builtInEnumeration(.errorKind)], isOpen: false,
                           source: source)
        case .enumeration(let name)?:
            return Matched(cases: context.signatures.cases[name] ?? [], payloads: [:],
                           isOpen: context.vocabulary.enumerations.contains { $0.name == name })
        case .builtInEnumeration(let enumeration)?:
            return Matched(cases: context.vocabulary.cases(of: enumeration), payloads: [:], isOpen: true)
        default:
            return nil
        }
    }

    /// One pattern of an arm, `.c` or `_`, against the cases `seen` holds already: N1203 when an arm above matches
    /// its case, when it follows `case _`, or when it is a `case _` after every case of a closed enumeration. Gives
    /// the name it binds to its case's payload, if any: only an arm of one pattern names one, and only for a case
    /// with a payload, else N0409 at the pattern.
    private mutating func pattern(
        _ pattern: SyntaxNode, of matched: Matched, alone: Bool, seen: inout Set<String>, afterWildcard: inout Bool
    ) -> Symbol? {
        let isWildcard = pattern.ownTokens.contains { $0.kind == .punctuator(.underscore) }
        if afterWildcard || (isWildcard && !matched.isOpen && seen.count == Set(matched.cases).count) {
            report(.unreachableCase, at: pattern.span, rule: "8.10.5", "An arm above already matches this case. "
                   + "Remove it.")
            if isWildcard { afterWildcard = true }
            return nil
        }
        if isWildcard {
            afterWildcard = true
            return nil
        }
        guard let name = pattern.ownTokens.first(where: { $0.kind == .name }) else { return nil }
        guard matched.cases.contains(text(name)) else {
            reportUnknown(.unknownName, text(name), at: span(name), among: matched.cases, "among the cases here")
            return nil
        }
        model.resolutions[CheckedModel.NodeID(pattern, in: tree)] = .enumerationCase(text(name))
        if !seen.insert(text(name)).inserted {
            report(.unreachableCase, at: pattern.span, rule: "8.10.5", "An arm above already matches `.\(text(name))`. "
                   + "Remove it.")
        }
        let names = pattern.node(.patternNames)?.ownTokens.filter { $0.kind == .name } ?? []
        guard !names.isEmpty else { return nil }
        guard alone, names.count == 1, let payload = matched.payloads[text(name)] else {
            report(.wrongArgumentCount, at: pattern.span, rule: "8.10.5", alone && matched.payloads[text(name)] == nil
                   ? "`.\(text(name))` has no payload, so its pattern names nothing."
                   : "Only an arm of one pattern names a payload, and with one name.")
            return nil
        }
        guard let source = matched.source else { return nil }
        let resolution: Resolution = text(name) == "loaded" ? .loadedPayload(source: source)
            : .failedPayload(source: source)
        return Symbol(text(names[0]), resolution, type: payload, at: span(names[0]), mustBeRead: true)
    }
}
