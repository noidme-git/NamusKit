import NamusSyntax

/// A declaration of the project: what it declares, its name, and its node.
struct Declared: Sendable {
    /// What it declares.
    let kind: DeclarationKind
    /// Its name: a TypeName, or a lower name in a library file.
    let name: String
    /// The declaration's node, in its file's tree.
    let node: SyntaxNode
    /// The file's tree.
    let tree: SyntaxTree

    /// The file's path.
    var file: String { tree.source.path }
}

/// A library file of the project (spec 5.2): its base name and the declarations it holds by their lower names.
struct LibraryFile: Sendable {
    /// The file's base name, which names it in the project's scope.
    let base: String
    /// The file's tree.
    let tree: SyntaxTree
    /// Its endpoints and functions, by name.
    let members: [String: Declared]
}

/// What the project's scope holds (spec 8.4.1): its screens, components, records and enumerations by TypeName,
/// each library file by its base name, and the manifest.
struct ProjectScope: Sendable {
    /// Screens, components, records and enumerations, by TypeName.
    var types: [String: Declared] = [:]
    /// The library files, by base name.
    var libraries: [String: LibraryFile] = [:]
    /// The manifest's `app` declaration.
    var app: Declared?

    /// The screens of the project, by name.
    var screens: [String: Declared] { types.filter { $0.value.kind == .screen } }
    /// The components of the project, by name.
    var components: [String: Declared] { types.filter { $0.value.kind == .component } }
}
