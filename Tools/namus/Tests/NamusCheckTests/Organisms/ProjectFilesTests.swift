import Testing
@testable import NamusCheck

/// A project's folder and its files (spec 8.3): a manifest at the top, source files anywhere but the resource
/// folders, and resource files where the 0.1 format puts them. Anything else is refused, about the whole file.
struct ProjectFilesTests {
    private static let home = "screen Home() {\n  body {\n    Text(\"Home\")\n  }\n}\n"

    @Test func aProjectWithoutAManifestIsN0201AboutTheWholeFile() {
        #expect(firstError(["Home.nms": Self.home]) == "N0201 app.nms the whole file")
    }

    @Test func theCorpusProjectIsAccepted() {
        #expect(firstError(withCorpus([:])) == nil)
    }

    @Test(arguments: [
        "notes.txt",
        "screens/notes.txt",
        "screens/app.nms",
        "themes/Extra.nms",
        "themes/more/Extra.nms",
        "data/Extra.nms",
        "fixtures/Extra.nms",
        "themes/readme.txt",
        "themes/more/plain.namus.json",
        "data/more/offers.json",
        "Other.xcstrings",
        "other.namus.json",
        "namus.lock.json"
    ])
    func anyOtherFileIsN0202AboutTheWholeFile(path: String) {
        #expect(firstError(withCorpus([path: "screen {"])) == "N0202 \(path) the whole file")
    }

    @Test(arguments: [
        "themes/dark.namus.json",
        "data/offers.json",
        "fixtures/products.json",
        "fixtures/more/notes.txt",
        "screens/Extra.nms",
        ".DS_Store",
        ".drafts/Broken.nms",
        "screens/.Broken.nms"
    ])
    func resourceFilesSourceFilesAndHiddenFilesAreNotN0202(path: String) {
        let text = path.hasSuffix(".nms") && !path.contains("/.") && !path.hasPrefix(".")
            ? "screen Extra() {\n  body {\n    Text(\"Extra\")\n  }\n}\n"
            : "{}"
        #expect(firstError(withCorpus([path: text])) == nil)
    }

    @Test func theSettingsFileIsTheOneTheManifestNames() {
        let manifest = corpusManifest.replacing(
            "  theme: \"plain\"\n", with: "  theme: \"plain\"\n  settings: \"remote\"\n"
        )
        #expect(firstError(withCorpus(["app.nms": manifest, "remote.namus.json": "{}"])) == nil)
        // The manifest names a file the project doesn't hold (N0315), which comes first in the order of 7.4.
        let other = checked(withCorpus(["app.nms": manifest, "settings.namus.json": "{}"])).diagnostics.map(written)
        #expect(other == ["N0315 app.nms 8:13", "N0202 settings.namus.json the whole file"])
    }

    @Test func theCatalogIsTheOneTheManifestNames() {
        let manifest = corpusManifest.replacing("\"Corpus\"", with: "\"Words\"")
        #expect(firstError(withCorpus(["app.nms": manifest, "Words.xcstrings": "{}"]))
            == "N0202 Corpus.xcstrings the whole file")
    }

    @Test func aSourceFileInAResourceFolderIsNeverRead() {
        // A syntax error in it is not reported: the file is refused whole.
        let checked = checked(withCorpus(["data/Broken.nms": "screen {"]))
        #expect(checked.diagnostics.map(written) == ["N0202 data/Broken.nms the whole file"])
    }
}
