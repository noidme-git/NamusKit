import Foundation
import Testing
@testable import NamusCheck

/// What the manifest and `theme.choose` name (spec 8.8.1, 8.4.3, 8.11.2): a theme and the theme choices by the ids
/// of theme files, the settings file by its id, a root screen, and a deep link's screen and its parameters.
struct ManifestReferenceTests {
    /// A screen with one parameter, `code`.
    private static let detail = "screen Detail(code: string plain) {\n  body {\n    Text(\"Item {code}\")\n  }\n}\n"

    /// The corpus manifest with `old` put as `new`.
    private static func manifest(_ old: String, _ new: String) -> String {
        corpusManifest.replacingOccurrences(of: old, with: new)
    }

    /// The corpus manifest with `lines` after its `theme`.
    private static func manifest(adding lines: String) -> String {
        manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n" + lines)
    }

    /// The corpus project with the manifest `app`, the screen `Detail`, and `files`.
    private static func project(_ app: String, _ files: [String: String] = [:]) -> [String: String] {
        withCorpus(["app.nms": app, "Detail.nms": detail].merging(files) { $1 })
    }

    /// The first error of `files`, with its candidates.
    private static func first(_ files: [String: String]) throws -> (written: String, candidates: [String]) {
        let first = try #require(checked(files).firstError)
        return (written(first), first.candidates)
    }

    // MARK: - Themes and the settings file, named by a string

    @Test func aThemeNoThemeFileHasIsN0309AtItsStringWithTheThemesAsCandidates() throws {
        let app = Self.manifest("theme: \"plain\"", "theme: \"plian\"")
        let first = try Self.first(Self.project(app))
        #expect(first.written == "N0309 app.nms " + position(of: "\"plian\"", in: app))
        #expect(first.candidates == ["plain"])
    }

    @Test func aThemeChoiceNoThemeFileHasIsN0309AtItsString() throws {
        let app = Self.manifest(adding: "  themeChoices: [\"plain\", \"dark\"]\n")
        let first = try Self.first(Self.project(app))
        #expect(first.written == "N0309 app.nms " + position(of: "\"dark\"", in: app))
        #expect(first.candidates == ["plain"])
        var dark = Self.project(app)
        dark["themes/dark.namus.json"] = dark["themes/plain.namus.json"]
        #expect(firstError(dark) == nil)
    }

    @Test func aSettingsFileTheProjectDoesNotHoldIsN0315AtItsStringWithNoCandidates() throws {
        let app = Self.manifest(adding: "  settings: \"remote\"\n")
        let first = try Self.first(Self.project(app))
        #expect(first.written == "N0315 app.nms " + position(of: "\"remote\"", in: app))
        #expect(first.candidates.isEmpty)
        let settings = ["remote.namus.json": "{\"values\": {\"region\": {\"type\": \"string\"}}}"]
        #expect(firstError(Self.project(app, settings)) == nil)
    }

    // MARK: - theme.choose

    /// The corpus project whose manifest offers `choices`, with a screen whose button calls `theme.choose(theme)`.
    private static func choosing(_ theme: String, among choices: String?) -> [String: String] {
        let app = choices.map { manifest(adding: "  themeChoices: [\($0)]\n") } ?? corpusManifest
        let shelf = "screen Shelf() {\n  body {\n    Button(\"Theme\") {\n      on tap { theme.choose(\(theme)) }\n"
            + "    }\n  }\n}\n"
        return project(app, ["Shelf.nms": shelf])
    }

    @Test func aThemeTheManifestOffersIsChosen() {
        #expect(firstError(Self.choosing("\"plain\"", among: "\"plain\"")) == nil)
    }

    @Test func aThemeTheManifestDoesNotOfferIsN0309WithTheChoicesAsCandidates() throws {
        let unknown = try Self.first(Self.choosing("\"plian\"", among: "\"plain\""))
        #expect(unknown.written == "N0309 Shelf.nms 4:29")
        #expect(unknown.candidates == ["plain"])
        let none = try Self.first(Self.choosing("\"plain\"", among: nil))
        #expect(none.written == "N0309 Shelf.nms 4:29")
        #expect(none.candidates.isEmpty)
    }

    @Test func aThemeIsChosenByAStringLiteral() {
        #expect(firstError(Self.choosing("\"pl\" + \"ain\"", among: "\"plain\"")) == "N0401 Shelf.nms 4:29")
    }

    // MARK: - A root

    /// A root is a call, with no arguments, of a screen with no parameters (8.8.1): any other call is N0401 at the
    /// value, in the manifest and in a tab.
    @Test(arguments: [
        ("  root: Home()\n", "  root: Detail()\n", "Detail()"),
        ("  root: Home()\n", "  root: Home(code: \"a\")\n", "Home(code"),
        ("  root: Home()\n", "  tab home {\n    title: \"Home\"\n    systemImage: \"house\"\n    root: Detail()\n  }\n",
         "Detail()")
    ])
    func aRootWithArgumentsOrParametersIsN0401AtTheValue(old: String, new: String, value: String) {
        let app = Self.manifest(old, new)
        #expect(firstError(Self.project(app)) == "N0401 app.nms " + position(of: value, in: app))
    }

    // MARK: - A deep link

    /// The corpus project with a deep link of `pattern` to `Detail`, which has the parameter `code`.
    private static func deepLink(_ pattern: String) -> (app: String, files: [String: String]) {
        let app = manifest("  backend api {", "  deepLink \"\(pattern)\" {\n    screen: Detail\n  }\n\n  backend api {")
        return (app, project(app))
    }

    @Test func aDeepLinkWhosePatternNamesTheScreensParametersIsAccepted() {
        #expect(firstError(Self.deepLink("corpus://item/{code}").files) == nil)
    }

    @Test func aNameInAPatternThatIsNoParameterOfTheScreenIsN0407WithTheParametersAsCandidates() throws {
        let link = Self.deepLink("corpus://item/{cod}")
        let first = try Self.first(link.files)
        #expect(first.written == "N0407 app.nms " + position(of: "cod}", in: link.app))
        #expect(first.candidates == ["code"])
    }

    /// A pattern that leaves out a required parameter of its screen, names one twice, or names one whose type has
    /// no place in a URL, is N0607 at the pattern, found at step 5 (8.12).
    @Test(arguments: ["corpus://item", "corpus://item/{code}/{code}"])
    func aPatternThatDoesNotCoverItsScreensParametersIsN0607AtThePattern(pattern: String) {
        let link = Self.deepLink(pattern)
        #expect(firstError(link.files) == "N0607 app.nms " + position(of: "\"corpus://", in: link.app))
    }

    @Test func aPatternThatNamesAParameterWithNoPlaceInAURLIsN0607() {
        let link = Self.deepLink("corpus://item/{code}")
        let list = "screen Detail(code: list<string> plain) {\n  body {\n    Text(\"Items\")\n  }\n}\n"
        #expect(firstError(link.files.merging(["Detail.nms": list]) { $1 })
            == "N0607 app.nms " + position(of: "\"corpus://", in: link.app))
    }
}
