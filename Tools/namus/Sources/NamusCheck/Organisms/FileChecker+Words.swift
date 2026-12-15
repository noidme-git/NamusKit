import NamusSyntax

// Words (spec 8.7.2, 8.7.3): what an interpolation in a text place reads, the words a string literal on its own there
// lowers to, one text per key, and the catalog's translations held to each format string, each error at the literal.

extension FileChecker {
    /// The kind of the placeholder an interpolation in a text place gives, its value `typed` and its path written at
    /// `path` (8.7.2): a number, a `string`, an `id`, a `date` or `money`, else N0401; and a `T?` proven present,
    /// else N0406. A `bool` or a case has no words in any locale, so it is N0401 too: words choose with `if` or
    /// `match`.
    mutating func placeholderKind(of typed: Typed, at path: SourceSpan, in scope: LocalScope) -> Placeholder.Kind? {
        guard var type = typed.type else { return nil }
        if case .optional(let wrapped) = type {
            guard let written = typed.path, scope.proven.contains(written) else {
                report(.optionalNotProven, at: path, rule: "8.7.2", "This value may be `null` here. Test it with "
                       + "`!= null` first, and show other words when it is.")
                return nil
            }
            type = wrapped
        }
        switch type {
        case .integer, .number, .decimal, .string, .id, .date, .money:
            return type == .integer ? .integer : .object
        case .bool, .enumeration, .builtInEnumeration:
            report(.typeMismatch, at: path, rule: "8.7.2", "A `\(Self.written(type))` has no words in any locale: "
                   + "shown, it reads the same in every language. Choose the words with `if` or `match`, so each has "
                   + "its key.")
            return nil
        default:
            report(.typeMismatch, at: path, rule: "8.7.2", "Words show a number, a `string`, an `id`, a `date` or "
                   + "`money`, and this is a `\(Self.written(type))`.")
            return nil
        }
    }

    /// Keeps `words`, of the string literal at `literal`, held by `holder` (8.7.3): two literals of the project that
    /// derive one key from two format strings are N1106 at the second; and the catalog's translations are held to
    /// the format string.
    mutating func keepWords(_ words: Words, of literal: SourceSpan, heldBy holder: SyntaxNode) {
        wordLiterals.insert(literal.start)
        guard model.addWords(words, at: CheckedModel.NodeID(holder, in: tree)) else {
            report(.stringKeyCollision, at: literal, rule: "8.7.3", found: words.key, "Another text of the project "
                   + "derives the key `\(words.key)`. Change one of the texts.")
            return
        }
        translations(of: words, at: literal)
    }

    /// The translations of `words` (8.7.3): every locale but the source locale has one (N0702), and each of them,
    /// with each plural variation the source locale has, holds the format string's placeholders: each of a position
    /// and a kind the format string has (N1207), and every position (N0703). Each code at most once, at `literal`.
    private mutating func translations(of words: Words, at literal: SourceSpan) {
        let signatures = context.signatures
        var problems: Set<DiagnosticCode> = []
        for locale in signatures.locales {
            let translation = signatures.catalog?.translation(of: words.key, in: locale)
            let formats = locale == signatures.sourceLocale ? translation?.variations ?? [] : translation?.formats ?? []
            if locale != signatures.sourceLocale, formats.isEmpty { problems.insert(.missingLocalization) }
            problems.formUnion(formats.compactMap { problem(of: $0, for: words) })
        }
        if problems.contains(.missingLocalization) {
            report(.missingLocalization, at: literal, rule: "8.7.3", found: words.key,
                   step: .intermediateRepresentation, "A locale of `locales` has no translation of `\(words.key)`, "
                   + "\"\(words.format)\", in the catalog. Add one.")
        }
        if problems.contains(.argumentCountMismatch) {
            report(.argumentCountMismatch, at: literal, rule: "8.7.3", found: words.key,
                   step: .intermediateRepresentation, "A translation of `\(words.key)` leaves out a placeholder of "
                   + "\"\(words.format)\". Write each one.")
        }
        if problems.contains(.placeholderMismatch) {
            report(.placeholderMismatch, at: literal, rule: "8.7.3", found: words.key, "A translation of "
                   + "`\(words.key)` has a placeholder that \"\(words.format)\" doesn't, or a `%` that starts none. "
                   + "Fix the translation in the catalog.")
        }
    }

    /// The code `format`, a translation of `words`, breaks, if any: N1207 for a `%` that starts no placeholder,
    /// placeholders both with and without a position, or a placeholder of a position or a kind the format string
    /// lacks; N0703 for a position of the format string it leaves out.
    private func problem(of format: String, for words: Words) -> DiagnosticCode? {
        guard let placeholders = Placeholder.read(format), placeholders.allSatisfy({ placeholder in
            placeholder.position <= words.kinds.count && words.kinds[placeholder.position - 1] == placeholder.kind
        }) else { return .placeholderMismatch }
        return Set(placeholders.map(\.position)).count == words.kinds.count ? nil : .argumentCountMismatch
    }
}
