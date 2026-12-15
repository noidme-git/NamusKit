/// The kind of a source file (spec 5.2), which follows from its name and the declarations it holds.
enum FileKind: Hashable, Sendable {
    /// `app.nms`: one `app` declaration, and no import.
    case app
    /// `package.nms`: one `package` declaration, and no import.
    case package
    /// `X.test.nms`: imports, then one or more `test` declarations.
    case test
    /// Imports, then one `screen`, `component` or `prompt` declaration; after a screen or a component, its own
    /// types: any number of `type` and `enum` declarations.
    case declaration
    /// Imports, then `type`, `enum`, `func`, `model` and `endpoint` declarations, in any mix.
    case library

    /// The declarations that make a file a declaration file, wherever they stand in it.
    static let drawing: Set<DeclarationKind> = [.screen, .component, .prompt]

    /// The kind of the file named `name`, which holds declarations of `kinds`, in order: a declaration file if it
    /// holds a screen, a component or a prompt anywhere, and a library file otherwise.
    init(name: Substring, kinds: [DeclarationKind]) {
        if name == "app.nms" {
            self = .app
        } else if name == "package.nms" {
            self = .package
        } else if name.hasSuffix(".test.nms") {
            self = .test
        } else if kinds.contains(where: Self.drawing.contains) {
            self = .declaration
        } else {
            self = .library
        }
    }

    /// Whether a declaration of `kind` fits a file of this kind as its declaration at `position`, from 0, after a
    /// first declaration of `first`. A declaration file's own types follow its screen or its component.
    func fits(_ kind: DeclarationKind, at position: Int, after first: DeclarationKind?) -> Bool {
        switch self {
        case .app: position == 0 && kind == .app
        case .package: position == 0 && kind == .package
        case .test: kind == .test
        case .declaration:
            position == 0 ? Self.drawing.contains(kind)
                : (first == .screen || first == .component) && (kind == .record || kind == .enumeration)
        case .library: [.record, .enumeration, .function, .model, .endpoint].contains(kind)
        }
    }

    /// Whether a file of this kind may hold imports.
    var takesImports: Bool { self != .app && self != .package }
}
