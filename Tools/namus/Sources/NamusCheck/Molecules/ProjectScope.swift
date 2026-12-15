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
/// each library file by its base name, and the manifest. A declaration file's own types are TypeNames of the project
/// that only their own file sees.
struct ProjectScope: Sendable {
    /// Screens, components, records and enumerations, by TypeName, own types included.
    var types: [String: Declared] = [:]
    /// The own types of the declaration files (5.2), each by its TypeName to the paths of the files that declare
    /// it: one, or more when a second file declares it again (N0318), so that each still sees its own. A TypeName
    /// whose first declaration is no own type has no entry.
    var ownTypes: [String: Set<String>] = [:]
    /// The library files, by base name.
    var libraries: [String: LibraryFile] = [:]
    /// The manifest's `app` declaration.
    var app: Declared?

    /// The screens of the project, by name.
    var screens: [String: Declared] { types.filter { $0.value.kind == .screen } }
    /// The components of the project, by name.
    var components: [String: Declared] { types.filter { $0.value.kind == .component } }

    /// Whether the file at `path` sees the TypeName `name` (8.4.1): every one but another file's own type.
    func sees(_ name: String, in path: String) -> Bool {
        ownTypes[name].map { $0.contains(path) } ?? true
    }

    /// What N0312 says of `name` in the file at `path` when it is another file's own type (8.4.1), or nil.
    func ownTypeMessage(_ name: String, in path: String) -> String? {
        guard let files = ownTypes[name], !files.contains(path), let file = files.min() else { return nil }
        return "`\(name)` is an own type of `\(file)`, which only that file sees. To name it here, declare it in a "
            + "library file."
    }

    /// The declaration the TypeName `name` names where the file at `path` sees it, if any.
    func type(_ name: String, in path: String) -> Declared? {
        sees(name, in: path) ? types[name] : nil
    }
}
