import Foundation
import NamusSyntax
import Testing
@testable import NamusCheck

/// What a TypeName call is (spec 8.9.1): each place of the table takes the kinds its row names, and the model keeps
/// what the callee names. A TypeName of a kind its place doesn't take, or another name visible there, is N1107 at the
/// callee; only a name nothing declares is N0311 in a view and N0301 where a screen is taken, with its candidates
/// (8.4.3).
struct TypeNameCallTests {
    /// A component of the project, whose root view is one text.
    private static let card = "molecule Card() {\n  Text(\"Card\")\n}\n"

    /// A library file with a record of the project.
    private static let lines = "type Line {\n  id: id plain\n}\n"

    /// The corpus project with the component `Card`, the record `Line` and `files`, and `Home`'s body holding
    /// `lines`, each indented by four spaces, from line 3.
    private static func home(_ lines: String..., files: [String: String] = [:]) -> [String: String] {
        let body = lines.map { "    \($0)\n" }.joined()
        let home = "screen Home() {\n  body {\n\(body)  }\n}\n"
        return withCorpus(["Card.nms": card, "lines.nms": Self.lines, "Home.nms": home].merging(files) { $1 })
    }

    /// `Home`'s body: a text whose `fallback` is `call`, whose callee is at line 4, column 17.
    private static func fallback(_ call: String) -> [String: String] {
        home("Text(\"Shop\")", "  .fallback(\(call))")
    }

    /// `Home`'s body: a button whose tap pushes `call`, whose callee is at line 4, column 30.
    private static func pushing(_ call: String) -> [String: String] {
        home("Button(\"Go\") {", "  on tap { navigate.push(\(call)) }", "}")
    }

    /// The corpus project whose manifest has `old` put as `new`.
    private static func manifest(_ old: String, _ new: String) -> (app: String, files: [String: String]) {
        let app = corpusManifest.replacingOccurrences(of: old, with: new)
        return (app, home("Text(\"Shop\")", files: ["app.nms": app]))
    }

    // MARK: - The argument of `fallback`

    @Test(arguments: ["Text(\"Offline\")", "ProgressView()", "Card()"])
    func anAtomOrAComponentIsDrawnAsTheFallback(_ call: String) {
        #expect(firstError(Self.fallback(call)) == nil)
    }

    @Test(arguments: [("Text(\"Offline\")", "Text", Resolution.atom("Text")), ("Card()", "Card", .component("Card"))])
    func theModelKeepsWhatTheFallbacksCalleeNames(_ call: String, _ callee: String, _ expected: Resolution) throws {
        let project = checked(Self.fallback(call))
        let tree = try #require(project.sources.first { $0.source.path == "Home.nms" })
        let node = try #require(firstNode(in: tree) { $0.kind == .nameExpression && $0.text == callee })
        #expect(project.model.resolutions[CheckedModel.NodeID(node, in: tree)] == expected)
    }

    @Test func aScreenGivenToFallbackIsN1107AtItsCallee() {
        #expect(firstError(Self.fallback("Home()")) == "N1107 Home.nms 4:17")
    }

    @Test func theFallbacksAtomIsHeldToItsParameters() {
        #expect(firstError(Self.fallback("Text(\"Offline\", role: .loud)")) == "N0407 Home.nms 4:40")
    }

    @Test func aNameNothingDeclaresGivenToFallbackIsN0311WithTheAtomsAndComponents() throws {
        let found = try #require(checked(Self.fallback("Crad()")).firstError)
        #expect(written(found) == "N0311 Home.nms 4:17")
        #expect(found.candidates.first == "Card")
    }

    // MARK: - Where a screen is taken

    @Test(arguments: ["Card()", "ProgressView()", "Line(id: \"a\")"])
    func aComponentAnAtomOrARecordPushedIsN1107AtItsCallee(_ call: String) {
        #expect(firstError(Self.pushing(call)) == "N1107 Home.nms 4:30")
    }

    /// A name that is no TypeName but is declared where a screen is taken: a state, a root or a built-in function.
    @Test(arguments: ["shown()", "app()", "count()"])
    func aNameOfAnotherKindPushedIsN1107AtIt(_ call: String) {
        let home = "screen Home() {\n  state shown: bool plain = false\n\n  body {\n    Button(\"Go\") {\n"
            + "      on tap { navigate.push(\(call)) }\n    }\n  }\n}\n"
        #expect(firstError(withCorpus(["Home.nms": home])) == "N1107 Home.nms " + position(of: call, in: home))
    }

    @Test func aScreenNothingDeclaresIsN0301WithTheScreensAsCandidates() throws {
        let found = try #require(checked(Self.pushing("Hmoe()")).firstError)
        #expect(written(found) == "N0301 Home.nms 4:30")
        #expect(found.candidates.first == "Home")
    }

    @Test func aComponentAsTheRootIsN1107AtItsCallee() {
        #expect(firstError(Self.manifest("root: Home()", "root: Card()").files) == "N1107 app.nms 4:9")
    }

    @Test func aComponentAsADeepLinksScreenIsN1107AtItsName() {
        let entry = "  deepLink \"corpus://card\" {\n    screen: Card\n  }\n\n  backend api {"
        let link = Self.manifest("  backend api {", entry)
        #expect(firstError(link.files) == "N1107 app.nms " + position(of: "Card\n", in: link.app))
    }

    /// The root's row takes a screen of the project, where `navigate.push`'s takes a native screen too.
    @Test func aNativeScreenAsTheRootIsN1107() {
        var vocabulary = Vocabulary.conformance
        vocabulary.nativeScreens = [Vocabulary.NativeScreen("scanner", parameters: [])]
        let root = Self.manifest("root: Home()", "root: Scanner()")
        #expect(firstError(root.files, vocabulary: vocabulary) == "N1107 app.nms 4:9")
    }

    // MARK: - A property whose table names a built-in record

    /// The corpus backend with a `writeBudget` of `value`.
    private static func budget(_ value: String) -> (app: String, files: [String: String]) {
        manifest("    route: .direct\n", "    route: .direct\n    writeBudget: \(value)\n")
    }

    @Test func aComponentGivenAsABuiltInRecordIsN1107AtItsCallee() {
        let budget = Self.budget("Card()")
        #expect(firstError(budget.files) == "N1107 app.nms " + position(of: "Card()", in: budget.app))
    }

    /// Built-in records are in no scope (8.5.1): another TypeName nothing declares is N0312, as in any place but a
    /// view call and a screen's (8.4.3).
    @Test func aTypeNameNothingDeclaresGivenAsABuiltInRecordIsN0312AtIt() {
        let budget = Self.budget("Budget(burst: 1, refillPerSecond: 1)")
        #expect(firstError(budget.files) == "N0312 app.nms " + position(of: "Budget(", in: budget.app))
    }

    @Test func theBuiltInRecordItsTableNamesIsBuilt() {
        #expect(firstError(Self.budget("WriteBudget(burst: 1, refillPerSecond: 1)").files) == nil)
    }

    // MARK: - A view statement

    @Test(arguments: ["Line(id: \"a\")", "Tone()"])
    func aRecordOrAnEnumerationCalledInAViewIsN1107AtItsCallee(_ call: String) {
        #expect(firstError(Self.home(call)) == "N1107 Home.nms 3:5")
    }

    @Test func aViewNothingDeclaresIsN0311WithTheAtomsAndComponentsAsCandidates() throws {
        let found = try #require(checked(Self.home("Crad()")).firstError)
        #expect(written(found) == "N0311 Home.nms 3:5")
        #expect(found.candidates.first == "Card")
    }
}
