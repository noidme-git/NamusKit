import NamusSyntax
import Testing
@testable import NamusCheck

/// Native screens (spec 8.9.1): the screens a host draws itself, each called by its 0.1 identifier with the first
/// letter made upper case, and named in the one set of TypeNames the project's declarations share (8.3).
struct NativeScreenTests {
    /// The vocabulary of the vectors with one native screen, `scanner`, which takes an optional `prompt`.
    private static let vocabulary: Vocabulary = {
        var vocabulary = Vocabulary.conformance
        vocabulary.nativeScreens = [
            Vocabulary.NativeScreen("scanner", parameters: [Vocabulary.Parameter("prompt", .string)])
        ]
        return vocabulary
    }()

    /// The corpus project with a screen whose button pushes `call`.
    private static func pushing(_ call: String) -> [String: String] {
        withCorpus([
            "Shelf.nms": "screen Shelf() {\n  body {\n    Button(\"Scan\") {\n      on tap { navigate.push(\(call)) }\n"
                + "    }\n  }\n}\n"
        ])
    }

    @Test func aNativeScreenIsPushedByItsIdentifierWithTheFirstLetterMadeUpperCase() {
        #expect(firstError(Self.pushing("Scanner(prompt: \"Point at a code\")"), vocabulary: Self.vocabulary) == nil)
    }

    @Test func theModelKeepsAPushedNativeScreenByItsIdentifier() throws {
        let project = checked(Self.pushing("Scanner()"), vocabulary: Self.vocabulary)
        let tree = try #require(project.sources.first { $0.source.path == "Shelf.nms" })
        let callee = try #require(firstNode(in: tree) { $0.kind == .nameExpression && $0.text == "Scanner" })
        #expect(project.model.resolutions[CheckedModel.NodeID(callee, in: tree)] == .nativeScreen("scanner"))
    }

    @Test func anUnknownScreenListsANativeScreenByTheNameItIsCalledBy() throws {
        let found = try #require(checked(Self.pushing("Scaner()"), vocabulary: Self.vocabulary).firstError)
        #expect(written(found) == "N0301 Shelf.nms 4:30")
        #expect(found.candidates.first == "Scanner")
        #expect(!found.candidates.contains("scanner"))
    }

    @Test func aScreenOfTheProjectWithANativeScreensTypeNameIsN0318() {
        let files = withCorpus(["Scanner.nms": "screen Scanner() {\n  body {\n    Text(\"Scan\")\n  }\n}\n"])
        #expect(firstError(files, vocabulary: Self.vocabulary) == "N0318 Scanner.nms 1:8")
    }

    @Test func aNativeScreenDrawnAsAViewIsN1107() {
        let drawn = withCorpus(["Shelf.nms": "screen Shelf() {\n  body {\n    Scanner()\n  }\n}\n"])
        #expect(firstError(drawn, vocabulary: Self.vocabulary) == "N1107 Shelf.nms 3:5")
    }
}
