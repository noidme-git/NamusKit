import Foundation
@testable import NamusKitLanguage

/// A project held in memory, as path and JSON text, that a test changes one file at a time and validates.
///
/// ``minimal`` is the smallest valid project: a manifest with a stack, a theme, one screen and a String Catalog. Each
/// rule's test starts from it, changes what the rule is about, and expects exactly the diagnostic the rule gives.
struct TestProject {
    /// The files' text, by path.
    var files: [String: String]
    /// The words the String Catalog holds, by key, in every locale the manifest declares.
    var words: [String: String] = ["home.title": "Home"]
    /// The locales the catalog translates into.
    var catalogLocales: [String] = ["en"]

    static let manifest = #"""
    {
      "namus": "0.1", "kind": "app", "id": "test", "minimumRenderer": "0.1",
      "strings": { "table": "Namus", "locales": ["en"] },
      "theme": { "default": "brand" },
      "navigation": { "stack": { "root": "home" } }
    }
    """#

    static let theme = #"""
    { "namus": "0.1", "kind": "theme", "id": "brand", "family": "solid", "brand": { "accent": "#1F7A6D" } }
    """#

    /// The smallest valid project.
    static var minimal: TestProject {
        TestProject(files: [
            "app.namus.json": manifest,
            "themes/brand.namus.json": theme,
            "screens/home.namus.json": screen(
                "home",
                body: #"{ "type": "Text", "props": { "text": { "string": "home.title" } } }"#
            )
        ])
    }

    /// The text of a screen with `body`, and `extra` keys (written with a trailing comma) before it.
    static func screen(
        _ id: String,
        title: String = #"{ "string": "home.title" }"#,
        extra: String = "",
        body: String
    ) -> String {
        """
        { "namus": "0.1", "kind": "screen", "id": "\(id)", "title": \(title), \(extra) "body": \(body) }
        """
    }

    // MARK: Changing

    /// The project with the file at `path` holding `text`.
    func with(_ path: String, _ text: String) -> TestProject {
        var project = self
        project.files[path] = text
        return project
    }

    /// The project with the home screen's body replaced, and `extra` screen keys (each ending in a comma).
    func home(extra: String = "", body: String) -> TestProject {
        with("screens/home.namus.json", Self.screen("home", extra: extra, body: body))
    }

    /// The project with the manifest's members after `navigation` extended by `extra`, written as `"key": value`.
    func manifest(adding extra: String, locales: [String] = ["en"]) -> TestProject {
        let localeList = locales.map { "\"\($0)\"" }.joined(separator: ", ")
        var project = with("app.namus.json", """
        {
          "namus": "0.1", "kind": "app", "id": "test", "minimumRenderer": "0.1",
          "strings": { "table": "Namus", "locales": [\(localeList)] },
          "theme": { "default": "brand" },
          "navigation": { "stack": { "root": "home" } }\(extra.isEmpty ? "" : ",")
          \(extra)
        }
        """)
        project.catalogLocales = locales
        return project
    }

    /// The project with more words in its catalog.
    func adding(words: [String: String]) -> TestProject {
        var project = self
        project.words.merge(words) { _, new in new }
        return project
    }

    /// The project without the file at `path`.
    func removing(_ path: String) -> TestProject {
        var project = self
        project.files[path] = nil
        return project
    }

    // MARK: Files

    /// The String Catalog's text for ``words`` in ``catalogLocales``.
    var catalogText: String {
        var strings: [String: Any] = [:]
        for (key, value) in words {
            var localizations: [String: Any] = [:]
            for locale in catalogLocales {
                localizations[locale] = ["stringUnit": ["state": "translated", "value": value]]
            }
            strings[key] = ["localizations": localizations]
        }
        let catalog: [String: Any] = ["sourceLanguage": "en", "version": "1.0", "strings": strings]
        let data = (try? JSONSerialization.data(withJSONObject: catalog, options: [.sortedKeys])) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    /// The project's files, with the catalog, unless a test put its own.
    var projectFiles: ProjectFiles {
        var contents = files.mapValues { Data($0.utf8) }
        if contents["Namus.xcstrings"] == nil, !words.isEmpty {
            contents["Namus.xcstrings"] = Data(catalogText.utf8)
        }
        return ProjectFiles(contents)
    }

    /// The project's files with a lock that lists each.
    var lockedFiles: ProjectFiles {
        var files = projectFiles
        files.contents[HashLock.fileName] = HashLock().lockFile(for: files.contents, renderer: "0.1.0")
        return files
    }

    // MARK: Validating

    /// The validated app.
    @discardableResult
    func validate(
        vocabulary: Vocabulary = TestVocabulary.standard,
        configuration: BuildConfiguration = .release,
        limits: Limits = .standard
    ) throws(LanguageError) -> ValidatedApp {
        let validator = Validator(vocabulary: vocabulary, limits: limits, configuration: configuration, log: .disabled)
        return try validator.validate(projectFiles)
    }

    /// Every diagnostic validation gives: the errors when it fails, the warnings when it passes.
    func diagnostics(
        vocabulary: Vocabulary = TestVocabulary.standard,
        configuration: BuildConfiguration = .release,
        limits: Limits = .standard
    ) -> [Diagnostic] {
        do {
            return try validate(vocabulary: vocabulary, configuration: configuration, limits: limits).warnings
        } catch {
            return error.diagnostics
        }
    }

    /// The codes of the errors validation gives, sorted, each once.
    func errors(
        vocabulary: Vocabulary = TestVocabulary.standard,
        configuration: BuildConfiguration = .release
    ) -> [Diagnostic.Code] {
        let codes = diagnostics(vocabulary: vocabulary, configuration: configuration).filter { $0.severity == .error }
            .map(\.code)
        return Array(Set(codes)).sorted { $0.number < $1.number }
    }

    /// The codes of the warnings validation gives, sorted, each once.
    func warnings(vocabulary: Vocabulary = TestVocabulary.standard) -> [Diagnostic.Code] {
        let codes = diagnostics(vocabulary: vocabulary).filter { $0.severity == .warning }.map(\.code)
        return Array(Set(codes)).sorted { $0.number < $1.number }
    }
}

/// The example projects in `docs/namus/examples`, read from the package's folder.
enum ExampleProjects {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitLanguageTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The examples' names.
    static let names = ["shop", "chat"]

    /// The folder of the example `name`.
    static func folder(_ name: String) -> URL {
        root.appending(path: "docs/namus/examples").appending(path: name)
    }

    /// The files of the example `name`, read as an app reads them.
    static func files(_ name: String) throws -> ProjectFiles {
        try ProjectFolder(url: folder(name), limits: .standard, log: .disabled).read()
    }
}
