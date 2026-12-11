import Foundation
import NamusKitCore
import NamusKitWire

/// Checks a whole project and, when nothing is wrong, makes the ``ValidatedApp`` a renderer runs: the only code that
/// can.
///
/// Reading checks each file alone (``DefinitionReader``); the validator checks how they fit together, in order:
/// 1. Every file sits where its kind goes, with the `id` its name gives, and there's exactly one manifest.
/// 2. Every reference resolves: screens, fragments, sources, endpoints, backends, links, alerts, named action lists,
///    tabs, themes, state, string keys, components, types, providers and capabilities.
/// 3. Every formula and binding type-checks, with narrowing, and every node's properties, slots and events fit its
///    component's schema.
/// 4. Every capability used is declared and registered, and runs from an event its trigger allows; every sensitive
///    value flows only where one may.
/// 5. Navigation reaches every screen, fragments and automatic `run`s don't loop, and the limits hold.
/// 6. The String Catalog has every key in every declared locale, with the arguments its words take.
///
/// Internal: apps reach it through ``AppLoader``, tools through ``ProjectCheck``.
struct Validator {
    let vocabulary: Vocabulary
    let limits: Limits
    let configuration: BuildConfiguration
    let reader: DefinitionReader
    let log: Log

    init(vocabulary: Vocabulary, limits: Limits, configuration: BuildConfiguration, log: Log) {
        self.vocabulary = vocabulary
        self.limits = limits
        self.configuration = configuration
        reader = DefinitionReader(limits: limits, log: log)
        var log = log
        log.category = "language.validator"
        self.log = log
    }

    /// The app `files` describe.
    ///
    /// - Throws: ``LanguageError/invalid(_:)`` with every error found, and the warnings beside them.
    func validate(_ files: ProjectFiles) throws(LanguageError) -> ValidatedApp {
        var (project, diagnostics) = read(files)
        diagnostics += vocabulary.problems
        if !diagnostics.contains(where: { $0.severity == .error }), let manifest = project.manifest {
            var linker = Linker(
                project: project,
                manifest: manifest,
                vocabulary: vocabulary,
                limits: limits,
                configuration: configuration
            )
            linker.link()
            diagnostics += linker.diagnostics
            if !diagnostics.contains(where: { $0.severity == .error }) {
                let warnings = Self.sorted(diagnostics)
                log.info(
                    """
                    Validated an app of \(project.screens.count) screen(s) and \(linker.totalNodes) node(s), with \
                    \(warnings.count) warning(s)
                    """
                )
                return linker.validatedApp(warnings: warnings)
            }
        }
        let sorted = Self.sorted(diagnostics)
        let errors = sorted.filter { $0.severity == .error }
        for error in errors.prefix(20) {
            log.error(
                """
                Invalid: \(public: error.code.number) \(public: error.code.rawValue) in \
                \(public: Self.loggable(error.file)) at \(public: error.pointer.loggable)
                """
            )
        }
        log.error("Refused an app with \(errors.count) error(s) and \(sorted.count - errors.count) warning(s)")
        throw .invalid(sorted)
    }

    // MARK: Reading

    /// Every file read and placed by its role, and the problems found doing so.
    func read(_ files: ProjectFiles) -> (ReadProject, [Diagnostic]) {
        var project = ReadProject()
        var diagnostics: [Diagnostic] = []
        guard files.contents.count <= limits.files,
            files.contents.values.reduce(0, { $0 + $1.count }) <= limits.projectBytes
        else {
            return (
                project,
                [
                    Diagnostic(
                        .projectTooLarge,
                        file: "",
                        at: .root,
                        "The project has more than \(limits.files) files or \(limits.projectBytes) bytes."
                    )
                ]
            )
        }
        for path in files.paths {
            guard let data = files.contents[path] else { continue }
            let role = FileRole(path: path)
            switch role {
            case .lock, .fixture:
                continue
            case .unexpected:
                diagnostics.append(
                    Diagnostic(
                        .unexpectedFile,
                        file: path,
                        at: .root,
                        """
                        No file of a project goes here. A project has \(FileFormat.manifestPath), screens/, \
                        fragments/, themes/, data/, a settings file, a String Catalog and the lock.
                        """
                    )
                )
            case .catalog:
                switch StringCatalog.read(data, file: path, limits: limits) {
                case .success(let catalog): project.catalogs[path] = catalog
                case .failure(let error): diagnostics += error.diagnostics
                }
            case .bundled(let name):
                project.bundled[name] = data
            case .definition(let kind, let id):
                do {
                    let definition = try reader.read(data, path: path)
                    diagnostics += place(definition, expectedKind: kind, id: id, path: path, in: &project)
                } catch {
                    diagnostics += error.diagnostics
                }
            }
        }
        if project.manifest == nil, !diagnostics.contains(where: { $0.code == .missingManifest }) {
            diagnostics.append(
                Diagnostic(
                    .missingManifest,
                    file: FileRole.manifestPath,
                    at: .root,
                    "A project has one app manifest, \(FileFormat.manifestPath), at the top of its folder."
                )
            )
        }
        return (project, diagnostics)
    }

    /// Puts a definition in its place, or says why it doesn't belong where it is.
    private func place(
        _ definition: Definition,
        expectedKind: String,
        id: Identifier?,
        path: String,
        in project: inout ReadProject
    ) -> [Diagnostic] {
        guard definition.kind == expectedKind else {
            return [
                Diagnostic(
                    .kindMismatch,
                    file: path,
                    at: JSONPointer.root.appending("kind"),
                    "A file here is of kind \(expectedKind), not \(definition.kind)."
                )
            ]
        }
        let idPointer = JSONPointer.root.appending("id")
        func mismatch(_ actual: Identifier) -> [Diagnostic] {
            guard let id, actual != id else { return [] }
            return [Diagnostic(.idMismatch, file: path, at: idPointer, "The file's id is its file name: \"\(id)\".")]
        }
        switch definition {
        case .app(let manifest):
            project.manifest = Located(path: path, value: manifest)
            return []
        case .screen(let screen):
            project.screens[screen.id] = Located(path: path, value: screen)
            return mismatch(screen.id)
        case .fragment(let fragment):
            project.fragments[fragment.id] = Located(path: path, value: fragment)
            return mismatch(fragment.id)
        case .theme(let theme):
            project.themes[theme.id] = Located(path: path, value: theme)
            return mismatch(theme.id)
        case .data(let data):
            project.dataFiles[data.id] = Located(path: path, value: data)
            return mismatch(data.id)
        case .settings(let settings):
            if let existing = project.settings {
                return [
                    Diagnostic(
                        .duplicateName,
                        file: path,
                        at: .root,
                        "A project has one settings file; \(existing.path) is another."
                    )
                ]
            }
            project.settings = Located(path: path, value: settings)
            return mismatch(settings.id)
        case .lock:
            return [
                Diagnostic(
                    .kindMismatch,
                    file: path,
                    at: JSONPointer.root.appending("kind"),
                    "The lockfile is \(Lockfile.fileName), at the top of the project."
                )
            ]
        }
    }

    // MARK: Order and logs

    /// Diagnostics in a stable order: by file, then where in it, then code.
    static func sorted(_ diagnostics: [Diagnostic]) -> [Diagnostic] {
        diagnostics.sorted {
            ($0.file, $0.pointer.description, $0.code.number, $0.message) < (
                $1.file, $1.pointer.description, $1.code.number, $1.message
            )
        }
    }

    /// A file's path when every part of it is a name the project's grammar allows, or `*` for anything else, so a
    /// log never carries a name someone gave a stray file.
    static func loggable(_ path: String) -> String {
        guard !path.isEmpty else { return "-" }
        let isPlain = path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { part in
            (1...64).contains(part.utf8.count)
                && part.utf8.allSatisfy {
                    ASCII.isLetterOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-")
                }
        }
        return isPlain ? path : "*"
    }
}

/// A value and the file it came from.
struct Located<Value: Sendable>: Sendable {
    let path: String
    let value: Value
}

/// The files of a project, read and placed by role, before they're linked.
struct ReadProject: Sendable {
    var manifest: Located<AppManifest>?
    var screens: [Identifier: Located<ScreenDefinition>] = [:]
    var fragments: [Identifier: Located<FragmentDefinition>] = [:]
    var themes: [Identifier: Located<ThemeDefinition>] = [:]
    var dataFiles: [Identifier: Located<DataDefinition>] = [:]
    var settings: Located<SettingsDefinition>?
    /// The String Catalogs by path; the manifest's table names the one used.
    var catalogs: [String: StringCatalog] = [:]
    /// The bundled content beside the data files, by file name, such as `helplines.json`.
    var bundled: [String: Data] = [:]
}

/// What a file is, by where it sits in the project.
enum FileRole: Equatable {
    /// A definition of a kind, and the identifier its file name gives (nil when the name isn't one).
    case definition(kind: String, id: Identifier?)
    /// A String Catalog at the top of the project.
    case catalog
    /// Bundled content beside the data files.
    case bundled(String)
    /// The lock.
    case lock
    /// A fixture: never shipped, never read.
    case fixture
    /// Nothing of a project goes here.
    case unexpected

    static let manifestPath = FileFormat.manifestPath
    static let suffix = FileFormat.fileSuffix

    /// The folders of each kind of definition.
    static let folders = ["screens": "screen", "fragments": "fragment", "themes": "theme", "data": "data"]

    init(path: String) {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.first == ProjectFiles.fixturesFolder, parts.count > 1 {
            self = .fixture
        } else if parts.count == 1 {
            let name = parts[0]
            if name == Self.manifestPath {
                self = .definition(kind: "app", id: nil)
            } else if name == Lockfile.fileName {
                self = .lock
            } else if name.hasSuffix(".xcstrings"), name.count > ".xcstrings".count {
                self = .catalog
            } else if name.hasSuffix(Self.suffix),
                      let id = Identifier(rawValue: String(name.dropLast(Self.suffix.count))) {
                self = .definition(kind: "settings", id: id)
            } else {
                self = .unexpected
            }
        } else if parts.count == 2, let kind = Self.folders[parts[0]] {
            let name = parts[1]
            if name.hasSuffix(Self.suffix) {
                let id = Identifier(rawValue: String(name.dropLast(Self.suffix.count)))
                self = id == nil ? .unexpected : .definition(kind: kind, id: id)
            } else if kind == "data", Grammar.staticFile.matches(name) {
                self = .bundled(name)
            } else {
                self = .unexpected
            }
        } else {
            self = .unexpected
        }
    }
}
