import NamusSyntax

/// Where a project's files go (spec 8.3): the manifest at the top, source files anywhere outside the resource
/// folders, and the resource files of the 0.1 format where that format puts them. The catalog and the settings file
/// are the ones the manifest names.
struct ProjectLayout: Sendable {
    /// What the manifest says a resource file at the top is named.
    enum Name: Equatable, Sendable {
        /// The manifest names it: the catalog `<name>.xcstrings`, the settings file `<name>.namus.json`.
        case named(String)
        /// The manifest names none, so there is none.
        case none
        /// The manifest can't say, because it is missing, can't be read, or gives a value that isn't a string
        /// literal: any file of the right form is taken to be the one it names, so only the manifest is refused.
        case unknown
    }

    /// The folders at the top of a project that hold resource files and never a source file.
    static let resourceFolders: Set<String> = ["themes", "data", "fixtures"]

    /// The name of the catalog, from the manifest's `stringTable`, or the app's name when it is left out (8.8.1).
    let stringTable: Name
    /// The id of the settings file, from the manifest's `settings`.
    let settings: Name

    /// The layout of a project whose manifest is `manifest`, or that has none.
    init(manifest: SyntaxTree?) {
        guard let manifest, manifest.firstError == nil,
              let app = manifest.root.nodes.first(where: { $0.kind == .appDeclaration })
        else {
            stringTable = .unknown
            settings = .unknown
            return
        }
        let written = Self.name(of: "stringTable", in: app, of: manifest)
        if written == .none, let appName = app.declaredName(in: manifest) {
            stringTable = .named(manifest.text(appName))
        } else {
            stringTable = written
        }
        settings = Self.name(of: "settings", in: app, of: manifest)
    }

    /// What `path` is in this project.
    func role(of path: String) -> FileRole {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if parts.contains(where: { $0.hasPrefix(".") }) { return .hidden }
        guard let last = parts.last, let top = parts.first else { return .unexpected }
        if parts.count == 1 { return role(atTop: last) }
        guard Self.resourceFolders.contains(String(top)) else {
            return last.hasSuffix(".nms") && last != "app.nms" ? .source : .unexpected
        }
        if last.hasSuffix(".nms") { return .unexpected }
        let ending = switch top {
        case "themes": ".namus.json"
        case "data": ".json"
        default: ""
        }
        guard !ending.isEmpty else { return .resource }
        return parts.count == 2 && Self.base(of: last, ending: ending) != nil ? .resource : .unexpected
    }

    /// What the file `name` at the top of the project is.
    private func role(atTop name: Substring) -> FileRole {
        if name == "app.nms" { return .manifest }
        if name.hasSuffix(".nms") { return .source }
        if let base = Self.base(of: name, ending: ".xcstrings") { return Self.role(base, named: stringTable) }
        if let base = Self.base(of: name, ending: ".namus.json") { return Self.role(base, named: settings) }
        return .unexpected
    }

    /// The file name's base before `ending`, or nil when it doesn't end so or has nothing before it.
    private static func base(of name: Substring, ending: String) -> Substring? {
        guard name.hasSuffix(ending), name.count > ending.count else { return nil }
        return name.dropLast(ending.count)
    }

    /// A resource at the top whose base name is `base`, where the manifest says `name`.
    private static func role(_ base: Substring, named name: Name) -> FileRole {
        switch name {
        case .named(let named): base == named ? .resource : .unexpected
        case .none: .unexpected
        case .unknown: .resource
        }
    }

    /// What the property `property` of `app` names: a string literal's value, none when it is missing, or unknown
    /// when its value is anything else.
    private static func name(of property: String, in app: SyntaxNode, of tree: SyntaxTree) -> Name {
        guard let members = app.nodes.first(where: { $0.kind == .memberBlock }),
              let found = members.nodes.first(where: {
                  $0.kind == .property && $0.tokens.first.map(tree.text) == property
              })
        else { return .none }
        guard let value = found.nodes.first, value.kind == .literalExpression, value.tokens.count == 1,
              let text = tree.value(ofString: value.tokens[0])?.plainText
        else { return .unknown }
        return .named(text)
    }
}
