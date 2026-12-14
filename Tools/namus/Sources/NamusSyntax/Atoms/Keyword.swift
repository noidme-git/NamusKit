// swiftlint:disable identifier_name
// The cases are the language's own words, and some, such as `do`, `if`, `in` and `on`, are two letters long.

/// Every word the grammar gives a meaning to (spec 4.10), in one table.
///
/// The surface syntax may change, so how a word is spelled and where it is a keyword are this table's alone. The
/// raw value is the word as written: the parser names words by case, never by spelling. A word is a
/// ``Token/Kind-swift.enum/name`` token wherever it stands. The parser asks ``positions`` which words start a member
/// and which start a declaration; any other production that takes a word matches it at its one place in the grammar.
/// Anywhere else a contextual keyword is an ordinary identifier (4.10.2). A new keyword needs the production it
/// starts as well.
public enum Keyword: String, CaseIterable, Sendable {
    // Hard keywords (4.10.1): never a name.
    case `await`, `case`, `catch`, `do`, `else`, `false`, finally, `for`, `if`, `in`, `let`, match, null, `return`
    case `true`, `try`
    // At the start of a declaration (4.10.2).
    case app, component, endpoint, `enum`, `func`, `import`, model, prompt, `public`, screen, test, type
    // At the start of a member.
    case action, alert, asks, bottom, derived, event, example, gen, instructions, limits, may, must, needs, never, on
    case persist, preview, says, source, state, toolbar, uses
    // An ordinary identifier that one row of the member table names: before `{` it starts no member (5.11).
    case body
    // In a parameter list, and in the block of a view call.
    case slot
    // In an alert.
    case button, role
    // In an example or a test.
    case expect, given
    // In a `for` head.
    case key
    // In a type, where they never name a type.
    case binding, max, plain, sensitive
    // Built-in type names, recognised in a type (4.10.5).
    case bool, date, decimal, duration, id, image, integer, list, loadable, map, money, number, result, string, text
    // Constraint words, recognised after `:` in a type parameter (4.10.5).
    case equatable, keyable, numeric, ordered
    // The two reserved words the grammar uses, each in one named position (4.10.3).
    case package, with

    /// Where a word is a keyword.
    public enum Position: Hashable, Sendable, CaseIterable {
        /// Everywhere: a hard keyword is never a name.
        case everywhere
        /// At the start of a declaration.
        case declarationStart
        /// At the start of a member.
        case memberStart
        /// At the start of a member and followed by `{`, where the word is N1051: a root view is written bare (5.11).
        /// The word is an Identifier there as everywhere else; no production takes it as a keyword.
        case bodyBlock
        /// In a parameter list.
        case parameterList
        /// In the block of a view call: an atom or a component.
        case viewCallBlock
        /// In an alert.
        case alert
        /// In an example or a test.
        case exampleOrTest
        /// In a `for` head.
        case forHead
        /// In a type, where the word never names a type.
        case type
        /// In a type, as the name of a built-in type.
        case builtInType
        /// After `:` in a type parameter, as a constraint.
        case constraint
        /// At the start of a package manifest (`package`).
        case packageManifest
        /// After `.`, in a record update (`with`).
        case recordUpdate
    }

    /// The positions where the word is a keyword, or, for `body`, the one place the grammar names it.
    public var positions: Set<Position> {
        switch self {
        case .await, .case, .catch, .do, .else, .false, .finally, .for, .if, .in, .let, .match, .null, .return, .true,
             .try:
            [.everywhere]
        case .app, .component, .endpoint, .enum, .func, .import, .model, .prompt, .public, .screen, .test, .type:
            [.declarationStart]
        case .on: [.memberStart, .viewCallBlock]
        case .body: [.bodyBlock]
        case .action, .alert, .asks, .bottom, .derived, .event, .example, .gen, .instructions, .limits, .may, .must,
             .needs, .never, .persist, .preview, .says, .source, .state, .toolbar, .uses:
            [.memberStart]
        case .slot: [.parameterList, .viewCallBlock]
        case .button, .role: [.alert]
        case .expect, .given: [.exampleOrTest]
        case .key: [.forHead]
        case .binding, .max, .plain, .sensitive: [.type]
        case .bool, .date, .decimal, .duration, .id, .image, .integer, .list, .loadable, .map, .money, .number,
             .result, .string, .text:
            [.builtInType]
        case .equatable, .keyable, .numeric, .ordered: [.constraint]
        case .package: [.packageManifest]
        case .with: [.recordUpdate]
        }
    }

    /// Whether the word is a hard keyword, never a name (4.10.1).
    public var isHard: Bool { positions.contains(.everywhere) }

    /// Whether the line needs more after this word, so that a line end after it is no statement end (4.7): true for
    /// the hard keywords other than `false`, `null`, `return` and `true`. After `.` the word is a member, as in
    /// `.in`, and the line can end there; the lexer checks the token before it.
    var needsMore: Bool {
        switch self {
        case .await, .case, .catch, .do, .else, .finally, .for, .if, .in, .let, .match, .try: true
        default: false
        }
    }

    /// The reserved words (4.10.3): never a name, kept for later versions. The grammar uses two of them, ``package``
    /// and ``with``, each in one named position.
    public static let reservedWords: Set<String> = [
        "async", "break", "class", "const", "continue", "default", "defer", "eval", "exec", "export", "extension",
        "guard", "impl", "internal", "loop", "macro", "module", "new", "package", "private", "protocol", "self",
        "static", "struct", "super", "switch", "this", "throw", "trait", "unsafe", "var", "where", "while", "with",
        "yield"
    ]
}

// swiftlint:enable identifier_name
