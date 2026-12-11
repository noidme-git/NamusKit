import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// The project as a whole: which files it has, where each goes, and the manifest's references.
@Suite struct ValidatorProjectTests {
    @Test func theMinimalProjectIsValidWithNoWarnings() throws {
        let app = try TestProject.minimal.validate()
        #expect(app.warnings.isEmpty)
        #expect(app.screens.keys.sorted() == ["home"])
        #expect(app.nodeCount == 1)
    }

    @Test func aProjectWithoutAManifestIsRefused() {
        #expect(TestProject.minimal.removing("app.namus.json").errors() == [.missingManifest])
    }

    @Test(arguments: [
        "notes.txt", "screens/home.json", "screens/Home.namus.json", "screens/nested/home.namus.json",
        "Settings.namus.json"
    ])
    func aFileWhereNoFileGoesIsRefused(path: String) {
        #expect(TestProject.minimal.with(path, "{}").errors().contains(.unexpectedFile))
    }

    @Test func aFileWhoseIDIsntItsNameIsRefused() {
        let project = TestProject.minimal.with(
            "screens/other.namus.json",
            TestProject.screen("home", body: #"{ "type": "Spacer" }"#)
        )
        #expect(project.errors() == [.idMismatch])
    }

    @Test func aFileOfAnotherKindInAFolderIsRefused() {
        let project = TestProject.minimal.with("screens/brand.namus.json", TestProject.theme)
        #expect(project.errors() == [.kindMismatch])
    }

    @Test func fixturesAreNeverRead() throws {
        let project = TestProject.minimal.with("fixtures/product.json", "this isn't JSON")
        #expect(throws: Never.self) { try project.validate() }
    }

    @Test func aProjectNeedingANewerRendererIsRefused() {
        let project = TestProject.minimal.with("app.namus.json", TestProject.manifest.replacingOccurrences(
            of: #""minimumRenderer": "0.1""#, with: #""minimumRenderer": "0.2""#
        ))
        #expect(project.errors() == [.rendererTooOld])
    }

    @Test func anUnknownRootScreenIsRefused() {
        let project = TestProject.minimal.with("app.namus.json", TestProject.manifest.replacingOccurrences(
            of: #""root": "home""#, with: #""root": "start""#
        ))
        #expect(project.errors().contains(.unknownScreen))
    }

    @Test func anUnknownThemeIsRefused() {
        let project = TestProject.minimal.removing("themes/brand.namus.json")
        #expect(project.errors() == [.unknownTheme])
    }

    @Test func tabsHaveUniqueIDsAndOneSearchTab() {
        let manifest = #"""
            {
              "namus": "0.1", "kind": "app", "id": "test", "minimumRenderer": "0.1",
              "strings": { "table": "Namus", "locales": ["en"] },
              "theme": { "default": "brand" },
              "navigation": { "tabs": [
                { "id": "home", "title": { "string": "home.title" }, "systemImage": "house", "root": "home", "role": "search" },
                { "id": "home", "title": { "string": "home.title" }, "systemImage": "magnifyingglass", "root": "home", "role": "search" }
              ] }
            }
            """#
        let diagnostics = TestProject.minimal.with("app.namus.json", manifest).diagnostics()
        #expect(diagnostics.filter { $0.code == .duplicateName }.count == 2)
    }

    @Test func aScreenNamedLikeANativeScreenIsRefused() {
        let project = TestProject.minimal
            .with("screens/camera.namus.json", TestProject.screen("camera", body: #"{ "type": "Spacer" }"#))
            .home(
                body:
                    #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "navigate.push", "screen": "camera" } ] } }"#
            )
        #expect(project.errors().contains(.duplicateName))
    }

    @Test func aStrayStringCatalogIsAWarning() {
        let project = TestProject.minimal.with("Other.xcstrings", #"{ "sourceLanguage": "en", "strings": {} }"#)
        #expect(project.warnings() == [.unexpectedFile])
    }

    @Test func aSettingsFileTheManifestDoesntNameIsAWarning() {
        let settings = #"{ "namus": "0.1", "kind": "settings", "id": "settings", "values": {} }"#
        #expect(TestProject.minimal.with("settings.namus.json", settings).warnings() == [.unexpectedFile])
    }

    @Test func aSettingsFileTheManifestNamesMustBeThere() {
        let project = TestProject.minimal.manifest(adding: #""settings": "settings""#)
        #expect(project.errors() == [.unknownSettings])
    }

    @Test func twoSettingsFilesAreRefused() {
        let settings = { (id: String) in #"{ "namus": "0.1", "kind": "settings", "id": "\#(id)", "values": {} }"# }
        let project = TestProject.minimal
            .manifest(adding: #""settings": "settings""#)
            .with("settings.namus.json", settings("settings"))
            .with("more.namus.json", settings("more"))
        #expect(project.errors().contains(.duplicateName))
    }

    @Test func aRegistrationThatBreaksTheRulesRefusesTheProject() {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(ComponentSchema("Card", properties: [.constant("title", .text)]))
        }
        #expect(vocabulary.problems.map(\.code) == [.invalidFormat])
        #expect(TestProject.minimal.errors(vocabulary: vocabulary) == [.invalidFormat])
    }

    @Test func diagnosticsComeSortedByFileThenPlace() {
        let project = TestProject.minimal
            .home(body: #"{ "type": "Txt" }"#)
            .with("screens/about.namus.json", TestProject.screen("about", body: #"{ "type": "Txt" }"#))
        let files = project.diagnostics().map(\.file)
        #expect(files == files.sorted())
    }
}

/// Words: the String Catalog, its keys, locales and arguments.
@Suite struct ValidatorWordsTests {
    @Test func anUnknownKeyIsRefused() {
        let project = TestProject.minimal.home(
            body: #"{ "type": "Text", "props": { "text": { "string": "home.missing" } } }"#
        )
        #expect(project.errors() == [.unknownStringKey])
    }

    @Test func aKeyWithoutEveryLocaleIsRefused() {
        var project = TestProject.minimal.manifest(adding: "", locales: ["en", "hi"])
        project.catalogLocales = ["en"]
        #expect(project.errors() == [.missingLocalization])
    }

    @Test func theArgumentsMatchTheFormat() {
        let project = TestProject.minimal
            .adding(words: ["home.count": "%lld items"])
            .home(body: #"{ "type": "Text", "props": { "text": { "string": "home.count" } } }"#)
        #expect(project.errors() == [.argumentCountMismatch])
    }

    @Test func anArgumentIsOneShowableValue() {
        let project = TestProject.minimal
            .adding(words: ["home.count": "%@"])
            .home(
                extra: #""params": { "tags": "list<string>" },"#,
                body:
                    #"{ "type": "Text", "props": { "text": { "string": "home.count", "args": [ { "=": "params.tags" } ] } } }"#
            )
        #expect(project.errors().contains(.typeMismatch))
    }

    @Test func anUnusedKeyIsAWarning() {
        #expect(TestProject.minimal.adding(words: ["home.spare": "Spare"]).warnings() == [.unusedString])
    }

    @Test func wordsWithoutACatalogAreRefused() {
        var project = TestProject.minimal
        project.words = [:]
        #expect(project.errors() == [.missingStringCatalog])
    }

    @Test func pluralVariationsCountTheirArguments() throws {
        let catalog = #"""
        {
          "sourceLanguage": "en",
          "strings": {
            "home.title": { "localizations": { "en": { "stringUnit": { "state": "translated", "value": "Home" } } } },
            "home.count": { "localizations": { "en": { "variations": { "plural": {
              "one": { "stringUnit": { "state": "translated", "value": "%lld item" } },
              "other": { "stringUnit": { "state": "translated", "value": "%lld items" } }
            } } } } }
          }
        }
        """#
        let project = TestProject.minimal
            .with("Namus.xcstrings", catalog)
            .home(body: #"{ "type": "Text", "props": { "text": { "string": "home.count", "args": [ 3 ] } } }"#)
        #expect(throws: Never.self) { try project.validate() }
    }
}
// swiftlint:enable line_length
