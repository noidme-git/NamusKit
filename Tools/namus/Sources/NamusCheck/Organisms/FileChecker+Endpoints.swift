import Foundation
import NamusSyntax

// Endpoints (spec 8.8.5): where the data comes from, the properties each endpoint takes, the segments of a path,
// the form of a bundled name, and the bounds of the values and the parameters, all errors of step 3 of 8.1.

extension FileChecker {
    /// An endpoint's properties, in the scope of its parameters (8.4.1), and the rules of 8.8.5 about them.
    mutating func endpoint(_ node: SyntaxNode) {
        let library = String(SourceFileName(path: tree.source.path).base)
        guard let nameToken = node.declaredName(in: tree) else { return }
        let signature = context.signatures.endpoints[library]?[text(nameToken)]
        let parameters = signature?.parameters ?? []
        endpointParameterCount(node)
        let scope = introducing(parameters, into: LocalScope())
        let given = properties(node.node(.propertyBlock)?.nodes ?? [], table: PropertyTables.endpoint,
                               what: "an endpoint", in: scope)
        let name = span(nameToken)
        guard let kind = endpointKind(given, at: name) else { return }
        endpointUses(given, kind: kind, isSourceEndpoint: signature?.isSourceEndpoint == true, at: name)
        if let path = given.value("path") { pathSegments(path, of: kind) }
        if let query = given.value("query") { queryBounds(query) }
        if let body = given.value("body") { bodyBounds(body) }
        if let bundled = given.value("bundled"), let value = plainString(bundled), !Forms.isBundledName(value) {
            report(.invalidFormat, at: bundled.span, rule: "8.12", found: value, "A bundled name is a small letter, "
                   + "then at most 47 letters, digits and `-`: the file `data/<name>.json`, named without `.json`.")
        }
        endpointBounds(given)
    }

    /// Where the endpoint's data comes from: exactly one of `backend`, `provider`, `socket` and `bundled`. A second
    /// is N1109 at its name; none is N0403 at the endpoint's name.
    private mutating func endpointKind(_ given: GivenProperties, at name: SourceSpan) -> EndpointKind? {
        let kinds = given.all.filter { EndpointKind(rawValue: $0.name) != nil }
        for extra in kinds.dropFirst() {
            guard let token = extra.node.ownTokens.first else { continue }
            report(.exclusiveProperties, at: span(token), rule: "8.8.5", found: extra.name, "An endpoint takes one "
                   + "of `backend`, `provider`, `socket` and `bundled`, and this one has `\(kinds[0].name)`.")
        }
        guard let first = kinds.first else {
            report(.missingProperty, at: name, rule: "8.8.5", "The endpoint doesn't say where its data comes from. "
                   + "Add `backend`, `provider`, `socket` or `bundled`.")
            return nil
        }
        return EndpointKind(rawValue: first.name)
    }

    /// The properties an endpoint of `kind` takes (``PropertyTables/endpointUses``): one its row doesn't allow is
    /// N1109 at its name, since lowering has no place for it (9.5.4); one its row requires and that is missing is
    /// N0403 at the endpoint's name.
    private mutating func endpointUses(
        _ given: GivenProperties, kind: EndpointKind, isSourceEndpoint: Bool, at name: SourceSpan
    ) {
        for property in given.all {
            guard let use = PropertyTables.endpointUses[property.name], let token = property.node.ownTokens.first,
                  !Self.allows(use, kind, isSourceEndpoint: isSourceEndpoint) else { continue }
            let only = switch use {
            case .backend: "an endpoint with `backend`"
            case .backendOrSocket: "an endpoint with `backend` or `socket`"
            case .sourceEndpoint: "a source endpoint: one with `backend` and `.get`, a provider, a socket or bundled"
            }
            report(.exclusiveProperties, at: span(token), rule: "8.8.5", found: property.name,
                   "`\(property.name)` does nothing on this endpoint: only \(only) takes it. Remove it.")
        }
        let required = PropertyTables.endpointUses.keys.sorted().filter { property in
            switch PropertyTables.endpointUses[property] {
            case .backend(let required)?: required && kind == .backend
            case .backendOrSocket?: kind == .backend || kind == .socket
            default: false
            }
        }
        requireProperties(required, of: given, at: name, rule: "8.8.5", what: "the endpoint")
    }

    /// Whether an endpoint of `kind` takes a property used as `use`.
    private static func allows(_ use: PropertyTables.EndpointUse, _ kind: EndpointKind, isSourceEndpoint: Bool)
    -> Bool {
        switch use {
        case .backend: kind == .backend
        case .backendOrSocket: kind == .backend || kind == .socket
        case .sourceEndpoint: isSourceEndpoint
        }
    }

    /// The segments of a path: the parts between its `/` characters, so `""` is one empty segment. A segment that is
    /// empty, `.` or `..`, or that mixes an interpolation with other text, is N0109 at the literal, and so is an
    /// interpolation in a socket's path. A path has 1 to 8 segments, and a fixed one is URL text of at most 64
    /// characters (8.12): N0110 for a count or a length, N0109 for a form.
    private mutating func pathSegments(_ node: SyntaxNode, of kind: EndpointKind) {
        guard let token = stringToken(node), let value = tree.value(ofString: token) else { return }
        let segments = Self.segments(of: value)
        let fixed = segments.compactMap { segment -> String? in
            guard segment.count == 1, case .text(let written) = segment[0] else { return nil }
            return written
        }
        if segments.count > 8 || fixed.contains(where: { $0.unicodeScalars.count > 64 }) {
            report(.outOfRange, at: span(token), rule: "8.12", "A path has 1 to 8 segments, and a fixed one has at "
                   + "most 64 characters.")
            return
        }
        let interpolates = { (segment: [StringLiteralValue.Part]) in
            segment.contains { if case .interpolation = $0 { true } else { false } }
        }
        if kind == .socket, segments.contains(where: interpolates) {
            report(.invalidFormat, at: span(token), rule: "8.8.5", "A socket's path has no interpolation.")
            return
        }
        let mixed = segments.contains { $0.isEmpty || ($0.count > 1 && interpolates($0)) }
        guard mixed || !fixed.allSatisfy(Forms.isURLText) else { return }
        report(.invalidFormat, at: span(token), rule: "8.8.5", "Each segment of a path is URL text, such as `posts`, "
               + "or one interpolation that names a parameter, such as `{id}`: never empty, `.` or `..`, and never "
               + "both.")
    }

    /// The segments of a path's value: the parts between its `/` characters, each with its text and
    /// interpolations.
    static func segments(of value: StringLiteralValue) -> [[StringLiteralValue.Part]] {
        var segments: [[StringLiteralValue.Part]] = [[]]
        for part in value.parts {
            guard case .text(let written) = part else {
                segments[segments.count - 1].append(part)
                continue
            }
            for (index, piece) in written.split(separator: "/", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { segments.append([]) }
                if !piece.isEmpty { segments[segments.count - 1].append(.text(String(piece))) }
            }
        }
        return segments
    }

    /// The bounds of a `query` (8.12): at most 16 keys, each URL text of at most 64 characters, and a fixed value
    /// of at most 256 characters.
    private mutating func queryBounds(_ node: SyntaxNode) {
        mapBounds(node, keys: 16, rule: "a `query`") { key in
            key.unicodeScalars.count > 64 ? .outOfRange : Forms.isURLText(key) ? nil : .invalidFormat
        }
        for entry in node.nodes where entry.kind == .mapEntry {
            guard let value = entry.nodes.last, let fixed = plainString(value), fixed.unicodeScalars.count > 256
            else { continue }
            report(.outOfRange, at: value.span, rule: "8.12", "A fixed value of a query has at most 256 characters.")
        }
    }

    /// The bounds of a `body` (8.12): at most 32 keys, each an identifier.
    private mutating func bodyBounds(_ node: SyntaxNode) {
        mapBounds(node, keys: 32, rule: "a `body`") { Forms.isIdentifier($0) ? nil : .invalidFormat }
    }

    /// N0110 at the map literal `node` when it has more than `keys` keys, and the code `check` gives each key that
    /// breaks its bound or its form, at the key; found by `step`.
    mutating func mapBounds(
        _ node: SyntaxNode, keys: Int, rule what: String, step: Step = .source, _ check: (String) -> DiagnosticCode?
    ) {
        let entries = node.nodes.filter { $0.kind == .mapEntry }
        if entries.count > keys {
            let holder = what.prefix(1).uppercased() + what.dropFirst()
            report(.outOfRange, at: node.span, rule: "8.12", step: step, "\(holder) has at most \(keys) keys.")
            return
        }
        for entry in entries {
            guard let key = entry.nodes.first, let written = plainString(key), let code = check(written) else {
                continue
            }
            report(code, at: key.span, rule: "8.12", found: written, step: step, "This key of \(what) breaks the "
                   + "bound or the form 8.12 gives it.")
        }
    }

    /// The bounds of an endpoint's values (8.8.5): `pageSize` and `maxResponseBytes` within
    /// ``PropertyTables/endpointBounds``, and a `timeout` and a cache's `maxAge` more than zero, each N0110 at the
    /// value: no limit is zero (P5).
    private mutating func endpointBounds(_ given: GivenProperties) {
        for (property, bounds) in PropertyTables.endpointBounds {
            guard let value = given.value(property), let number = Bounds.number(value, in: tree),
                  number < Decimal(bounds.lowerBound) || number > Decimal(bounds.upperBound) else { continue }
            report(.outOfRange, at: value.span, rule: "8.8.5", found: value.text,
                   "`\(property)` is from \(bounds.lowerBound) to \(bounds.upperBound).")
        }
        var durations: [SyntaxNode] = []
        if let timeout = given.value("timeout") { durations.append(timeout) }
        if let cache = given.value("cache") {
            for argument in cache.node(.arguments)?.nodes ?? [] where argument.ownTokens.first.map(text) == "maxAge" {
                if let value = argument.nodes.first { durations.append(value) }
            }
        }
        for duration in durations where duration.kind == .literalExpression {
            guard let token = duration.tokens.first, token.kind == .durationLiteral,
                  text(token).allSatisfy({ $0 == "0" || $0.isLetter }) else { continue }
            report(.outOfRange, at: duration.span, rule: "8.8.5", found: text(token),
                   "A `timeout` and a cache's `maxAge` are more than zero.")
        }
    }

    /// The parameters of an endpoint: at most 16 (8.12), an error of step 3. The 17th is N0110 at its name.
    private mutating func endpointParameterCount(_ node: SyntaxNode) {
        let parameters = node.node(.parameters)?.nodes.filter { $0.kind == .parameter } ?? []
        guard parameters.count > 16, let name = parameters[16].ownTokens.first else { return }
        report(.outOfRange, at: span(name), rule: "8.12", found: text(name), "An endpoint has at most 16 parameters.")
    }
}
