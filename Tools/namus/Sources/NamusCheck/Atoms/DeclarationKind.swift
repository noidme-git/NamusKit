import NamusSyntax

/// What a declaration declares (spec 5.3), by its head word.
enum DeclarationKind: Hashable, Sendable {
    /// `screen`.
    case screen
    /// `molecule`, `organism` or `template`.
    case component
    /// `model`.
    case model
    /// `type`: a record.
    case record
    /// `enum`.
    case enumeration
    /// `func`.
    case function
    /// `prompt`.
    case prompt
    /// `endpoint`.
    case endpoint
    /// `app`: the manifest.
    case app
    /// `package`.
    case package
    /// `test`.
    case test

    /// The kind of a node of `kind`, or nil when it is no declaration.
    init?(_ kind: SyntaxKind) {
        guard let declared = Self.byNode[kind] else { return nil }
        self = declared
    }

    private static let byNode: [SyntaxKind: DeclarationKind] = [
        .screenDeclaration: .screen, .componentDeclaration: .component, .modelDeclaration: .model,
        .recordDeclaration: .record, .enumDeclaration: .enumeration, .functionDeclaration: .function,
        .promptDeclaration: .prompt, .endpointDeclaration: .endpoint, .appDeclaration: .app,
        .packageDeclaration: .package, .testDeclaration: .test
    ]
}
