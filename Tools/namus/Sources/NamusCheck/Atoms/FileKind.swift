/// The kind of a source file (spec 5.2), which follows from its name and its first declaration.
enum FileKind: Hashable, Sendable {
    /// `app.nms`: one `app` declaration, and no import.
    case app
    /// `package.nms`: one `package` declaration, and no import.
    case package
    /// `X.test.nms`: imports, then one or more `test` declarations.
    case test
    /// Imports, then one `screen`, `molecule`, `organism`, `template` or `prompt` declaration.
    case declaration
    /// Imports, then `type`, `enum`, `func`, `model` and `endpoint` declarations, in any mix.
    case library

    /// The kind of the file named `name`, whose first declaration is of `first`.
    init(name: Substring, first: DeclarationKind?) {
        if name == "app.nms" {
            self = .app
        } else if name == "package.nms" {
            self = .package
        } else if name.hasSuffix(".test.nms") {
            self = .test
        } else if let first, [.screen, .component, .prompt].contains(first) {
            self = .declaration
        } else {
            self = .library
        }
    }

    /// Whether a declaration of `kind` fits a file of this kind as its declaration at `position`, from 0.
    func fits(_ kind: DeclarationKind, at position: Int) -> Bool {
        switch self {
        case .app: position == 0 && kind == .app
        case .package: position == 0 && kind == .package
        case .test: kind == .test
        case .declaration: position == 0
        case .library: [.record, .enumeration, .function, .model, .endpoint].contains(kind)
        }
    }

    /// Whether a file of this kind may hold imports.
    var takesImports: Bool { self != .app && self != .package }
}
