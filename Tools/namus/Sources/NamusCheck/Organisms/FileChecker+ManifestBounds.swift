import NamusSyntax

// The bounds of the manifest's values that a source can break (spec 8.12), found at step 5: its lists of locales,
// theme choices and image hosts, its string table's name, the names of `needs`, and the values of its entries. N0110
// is for a count or a length and N0109 for a form or an item given twice; a value that breaks both is N0110 only.
// The counts of its members and entries are ``DeclarationCounts``'.

extension FileChecker {
    /// The longest a URL of a backend or a link is, in characters.
    private static let longestURL = 512

    /// The longest a deep link's pattern is, in characters.
    private static let longestPattern = 200

    /// Checks the manifest's values against the bounds of 8.12: `given`, its properties; `entries`, its entries;
    /// `needs`, its `needs` clauses; and `appName`, the app's name, which is the string table when `stringTable` is
    /// left out, checked as if written there, with the span of the name (8.8.1).
    mutating func manifestBounds(
        _ given: GivenProperties, entries: [SyntaxNode], needs: [SyntaxNode], appName: Token?
    ) {
        if let locales = given.value("locales") {
            stringList(locales, counts: 1...64, form: (Forms.isLocale, "This isn't a locale: 2 or 3 small letters, "
                       + "then a script and a region if any, such as `en`, `hi-IN` or `zh-Hant-TW`."))
        }
        if let choices = given.value("themeChoices") {
            stringList(choices, counts: 0...8)
        }
        if let hosts = given.value("imageHosts") {
            stringList(hosts, counts: 0...16, form: ({ Forms.isHost(Substring($0)) }, "This isn't a host: two or "
                       + "more labels of small letters, digits and `-`, joined by `.`."))
        }
        if let table = given.value("stringTable") {
            if let name = plainString(table), !Forms.isStringTable(name) {
                report(.invalidFormat, at: table.span, rule: "8.12", found: name, step: .intermediateRepresentation,
                       "A string table's name is a capital letter, then at most 31 letters and digits.")
            }
        } else if let appName, !Forms.isStringTable(text(appName)) {
            report(.invalidFormat, at: span(appName), rule: "8.12", found: text(appName),
                   step: .intermediateRepresentation, "With `stringTable` left out, the app's name is the string "
                   + "table's, which is a capital letter, then at most 31 letters and digits. Write `stringTable`.")
        }
        for entry in entries { entryBounds(entry) }
        for name in needs.flatMap(\.nodes) where name.kind == .qualifiedName
            && name.tokens.count(where: { $0.kind == .name }) > 4 {
            report(.invalidFormat, at: name.span, rule: "8.12", found: name.text, step: .intermediateRepresentation,
                   "A name in `needs` has 1 to 4 parts.")
        }
    }

    /// A list literal of strings: N0110 at the list for a count outside `counts`, else N0109 at the list for a
    /// string given twice; and N0109 at each string that fails the test of `form`, with its message.
    private mutating func stringList(
        _ list: SyntaxNode, counts: ClosedRange<Int>, form: (test: (String) -> Bool, message: String)? = nil
    ) {
        guard list.kind == .listLiteral else { return }
        let strings = list.nodes.compactMap { node in plainString(node).map { (node: node, value: $0) } }
        if !counts.contains(list.nodes.count) {
            report(.outOfRange, at: list.span, rule: "8.12", step: .intermediateRepresentation,
                   "This list holds \(list.nodes.count) strings, and it holds \(counts.lowerBound) to "
                   + "\(counts.upperBound).")
        } else if let twice = Self.firstRepeated(strings.map(\.value)) {
            report(.invalidFormat, at: list.span, rule: "8.12", found: twice, step: .intermediateRepresentation,
                   "This list holds \"\(twice)\" twice. Keep one.")
        }
        guard let form else { return }
        for string in strings where !form.test(string.value) {
            report(.invalidFormat, at: string.node.span, rule: "8.12", found: string.value,
                   step: .intermediateRepresentation, form.message)
        }
    }

    /// The first of `values` that an earlier one equals, if any.
    private static func firstRepeated(_ values: [String]) -> String? {
        var seen: Set<String> = []
        return values.first { !seen.insert($0).inserted }
    }

    /// An entry's values: a tab's `systemImage`; a backend's `baseURL` and `credential`; a link's `params` and
    /// `url`; and a deep link's pattern.
    private mutating func entryBounds(_ entry: SyntaxNode) {
        var values: [String: SyntaxNode] = [:]
        for property in entry.node(.propertyBlock)?.nodes ?? [] where property.kind == .property {
            guard let name = property.ownTokens.first.map(text), values[name] == nil else { continue }
            values[name] = property.nodes.last
        }
        switch entry.ownTokens.first.map(text) {
        case EntryWord.tab.rawValue?: tabBounds(values)
        case EntryWord.backend.rawValue?: backendBounds(values)
        case EntryWord.link.rawValue?: linkBounds(values)
        case "deepLink"?: entry.ownTokens.dropFirst().first.map { patternBounds($0) }
        default: break
        }
    }

    /// A tab's `systemImage`: 1 to 6 runs of small letters and digits, joined by `.`.
    private mutating func tabBounds(_ values: [String: SyntaxNode]) {
        guard let image = values["systemImage"], let name = plainString(image), !Forms.isSystemImage(name) else {
            return
        }
        report(.invalidFormat, at: image.span, rule: "8.12", found: name, step: .intermediateRepresentation,
               "A tab's `systemImage` is 1 to 6 runs of small letters and digits, joined by `.`.")
    }

    /// A backend's `baseURL`, of its length and form, and its `credential`, an identifier.
    private mutating func backendBounds(_ values: [String: SyntaxNode]) {
        if let url = values["baseURL"], let written = plainString(url) {
            lengthAndForm(url.span, length: written.unicodeScalars.count, most: Self.longestURL,
                          isForm: Forms.isBaseURL(written), "A `baseURL` is `https://`, a host, a port if any, then "
                          + "any number of `/` and URL text, then `/`.")
        }
        if let credential = values["credential"], let name = plainString(credential), !Forms.isIdentifier(name) {
            report(.invalidFormat, at: credential.span, rule: "8.12", found: name, step: .intermediateRepresentation,
                   "A backend's `credential` is an identifier.")
        }
    }

    /// A link's `params`, at most 4 keys, each an identifier, and its `url`, of its length and form.
    private mutating func linkBounds(_ values: [String: SyntaxNode]) {
        if let params = values["params"], params.kind == .mapLiteral {
            mapBounds(params, keys: 4, rule: "a link's `params`", step: .intermediateRepresentation) {
                Forms.isIdentifier($0) ? nil : .invalidFormat
            }
        }
        guard let url = values["url"], let token = stringToken(url), let parts = tree.value(ofString: token)?.parts
        else { return }
        lengthAndForm(url.span, length: Self.loweredLength(of: parts), most: Self.longestURL,
                      isForm: Forms.isLinkURL(Self.texts(of: parts)), "A link's `url` is `https://`, a host, then "
                      + "parts, each a `/` and URL text or one interpolation that fills the part.")
    }

    /// A deep link's pattern, the string literal `token`, of its length and form.
    private mutating func patternBounds(_ token: Token) {
        guard let parts = tree.value(ofString: token)?.parts else { return }
        lengthAndForm(span(token), length: Self.loweredLength(of: parts), most: Self.longestPattern,
                      isForm: Forms.isDeepLinkPattern(Self.texts(of: parts)), "A deep link's pattern is a scheme of "
                      + "small letters, digits, `+`, `.` and `-`, then `://`, then letters, digits, `/`, `.`, `_`, `-` "
                      + "and interpolations.")
    }

    /// A value of `length` characters at `place`: N0110 past `most`, else N0109 when it isn't of its form, `isForm`,
    /// with `message`.
    private mutating func lengthAndForm(
        _ place: SourceSpan, length: Int, most: Int, isForm: Bool, _ message: String
    ) {
        if length > most {
            report(.outOfRange, at: place, rule: "8.12", step: .intermediateRepresentation,
                   "This value has \(length) characters, and it has at most \(most).")
        } else if !isForm {
            report(.invalidFormat, at: place, rule: "8.12", step: .intermediateRepresentation, message)
        }
    }

    /// The length of the string a literal's parts lower to, in characters: each interpolation is written `{name}`.
    private static func loweredLength(of parts: [StringLiteralValue.Part]) -> Int {
        parts.reduce(0) { total, part in
            switch part {
            case .text(let text): total + text.unicodeScalars.count
            case .interpolation(let path, _): total + path.unicodeScalars.count + 2
            }
        }
    }

    /// The text of each of a literal's parts, or nil for an interpolation.
    private static func texts(of parts: [StringLiteralValue.Part]) -> [String?] {
        parts.map { part in
            if case .text(let text) = part { text } else { nil }
        }
    }
}
