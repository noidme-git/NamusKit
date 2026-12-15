import Foundation
import NamusSyntax
import Testing
@testable import NamusCheck

/// Names (spec 8.4): what each name binds to, what a name nothing declares reports, and what the model keeps.
struct ResolverTests {
    @Test func aNameNothingDeclaresIsN0407WithTheVisibleNamesAsCandidates() throws {
        let files = withCorpus([
            "Tally.nms": "screen Tally() {\n  state count: integer plain = 0\n\n  if cuont > 0 {\n"
                + "    Text(\"Some\")\n  }\n}\n"
        ])
        let found = try #require(checked(files).firstError)
        #expect(written(found) == "N0407 Tally.nms 4:6")
        #expect(found.candidates.first == "count")
        #expect(found.message.hasSuffix("The nearest name is count."))
    }

    @Test func aNameWithNoCandidatesHasAMessageThatEndsAtItsSentence() throws {
        // The corpus has no library file, so the place has no names: no candidates, and nothing after the sentence
        // (7.5).
        let files = withCorpus([
            "Notes.nms": "screen Notes() {\n  source entries: loadable<list<string>> = journal.entries()\n\n"
                + "  Text(\"Notes\")\n}\n"
        ])
        let found = try #require(checked(files).firstError)
        #expect(written(found) == "N0304 Notes.nms 2:44")
        #expect(found.candidates.isEmpty)
        #expect(found.message == "Nothing is named `journal` among the library files.")
    }

    /// The corpus names no settings file, so `settings` has no values: one read in an expression or an interpolation
    /// is N0407 at its name, with no candidates (8.4.2). With a file that declares it, it is read (CheckedModelTests).
    @Test(arguments: ["if settings.region == \"in\" {\n      Text(\"India\")\n    }", "Text(\"{settings.region}\")"])
    func aSettingsValueWithNoSettingsFileIsN0407AtItsName(_ view: String) throws {
        let screen = "screen Region() {\n  \(view)\n}\n"
        let found = try #require(checked(withCorpus(["Region.nms": screen])).firstError)
        #expect(written(found) == "N0407 Region.nms " + position(of: "region", in: screen))
        #expect(found.candidates.isEmpty)
    }

    /// N1103 gives the hidden name as a related location when the file declares it, and none for a root (8.4.4).
    @Test func aNameThatHidesAnotherIsN1103WithTheHiddenNameRelatedWhenAFileDeclaresIt() throws {
        let tags = "screen Tags(items: list<string> plain) {\n  for items in items key items {\n    Text(items)\n"
            + "  }\n}\n"
        let hiding = try #require(checked(withCorpus(["Tags.nms": tags])).firstError)
        #expect(written(hiding) == "N1103 Tags.nms 2:7")
        #expect(hiding.related.map(\.file) == ["Tags.nms"])
        let roots = "screen Roots() {\n  state env: bool plain = false\n\n  if env {\n    Text(\"On\")\n  }\n}\n"
        let root = try #require(checked(withCorpus(["Roots.nms": roots])).firstError)
        #expect(written(root) == "N1103 Roots.nms 2:9")
        #expect(root.related.isEmpty)
    }

    /// The effect areas, the first names of capabilities and the library files are known by their place (8.4.1): a
    /// parameter or a state with the same name hides nothing and reads as itself, and `x.e(…)` still calls the
    /// effect.
    @Test func aNameBesideAnEffectAreaHidesNothing() {
        let manifest = corpusManifest.replacingOccurrences(of: "  theme: \"plain\"\n",
                                                           with: "  theme: \"plain\"\n\n  needs share.show\n")
        let look = "screen Look(link: string plain) {\n  state share: bool plain = false\n\n  action send() {\n"
            + "    share = true\n    await share.show(text: link)\n  }\n\n  Button(\"Send\") { on tap { send() } }\n}\n"
        #expect(firstError(withCorpus(["app.nms": manifest, "Look.nms": look])) == nil)
    }

    @Test func aLambdaParameterThatHidesAStateIsN1103() {
        let files = withCorpus([
            "Picks.nms": "screen Picks(items: list<string> plain) {\n  state chosen: string plain = \"\"\n\n"
                + "  if any(items, chosen => chosen == \"a\") {\n    Text(\"Some\")\n  }\n}\n"
        ])
        #expect(firstError(files) == "N1103 Picks.nms 4:17")
    }

    @Test func aQualifiedNameIsBoundPartByPartAndItsLastPartHasTheCandidates() throws {
        let files = withCorpus([
            "Feed.nms": "screen Feed() {\n  source items: loadable<list<string>> = feeds.psts()\n\n"
                + "  Text(\"Feed\")\n}\n",
            "feeds.nms": feeds
        ])
        let found = try #require(checked(files).firstError)
        #expect(written(found) == "N0304 Feed.nms 2:48")
        #expect(found.candidates == ["posts"])
    }

    @Test func aNameGivenTwiceInOneScopeIsReportedOnce() {
        let files = withCorpus([
            "Twice.nms": "screen Twice(size: integer plain, size: integer plain) {\n  Text(\"{size}\")\n"
                + "}\n"
        ])
        #expect(checked(files).diagnostics.map(written) == ["N0318 Twice.nms 1:35"])
    }

    @Test func aCaseGivenTwiceIsN0318AndAMatchOverItsEnumerationStillChecks() {
        let files = withCorpus([
            "kinds.nms": "enum Kind {\n  case shirt\n  case shirt\n}\n",
            "Pick.nms": "screen Pick(kind: Kind plain) {\n  match kind {\n"
                + "    case .shirt => Text(verbatim(\"Shirt\"))\n  }\n}\n"
        ])
        #expect(checked(files).diagnostics.map(written) == ["N0318 kinds.nms 3:8"])
    }

    @Test func aCatchWithoutANameBindsNothing() {
        let manifest = corpusManifest.replacingOccurrences(of: "  theme: \"plain\"\n",
                                                           with: "  theme: \"plain\"\n\n  needs permission.request\n")
        let files = withCorpus([
            "app.nms": manifest,
            "Ask.nms": "screen Ask() {\n  state asked: bool plain = false\n\n  action ask() {\n    do {\n"
                + "      let granted = await permission.request(.camera)\n      asked = granted\n"
                + "    } catch {\n      asked = false\n    } finally {\n      asked = true\n    }\n  }\n\n"
                + "  Button(\"Ask\") {\n    on tap { ask() }\n  }\n}\n"
        ])
        #expect(firstError(files) == nil)
    }

    @Test func theModelKeepsWhatANameResolvesToAndItsType() throws {
        let files = withCorpus([
            "Tally.nms": "screen Tally() {\n  state count: integer plain = 0\n\n  if count > 0 {\n"
                + "    Text(\"Some\")\n  }\n}\n"
        ])
        let project = checked(files)
        #expect(project.firstError == nil)
        let tree = try #require(project.sources.first { $0.source.path == "Tally.nms" })
        let name = try #require(firstNode(in: tree) { $0.kind == .nameExpression && $0.text == "count" })
        let id = CheckedModel.NodeID(name, in: tree)
        #expect(project.model.resolutions[id] == .state("count"))
        #expect(project.model.types[id] == .integer)
        let spec = try #require(firstNode(in: tree) { $0.kind == .typeSpec })
        #expect(project.model.marks[CheckedModel.NodeID(spec, in: tree)] == .plain)
        #expect(project.model.types[CheckedModel.NodeID(spec, in: tree)] == .integer)
    }
}

/// A library file with one endpoint, `posts`, of the corpus's backend.
let feeds = "endpoint posts() -> list<string> plain {\n  backend: .api\n  method: .get\n  path: \"posts\"\n}\n"

/// The first node of `tree`, in source order, that `matches`.
func firstNode(in tree: SyntaxTree, where matches: (SyntaxNode) -> Bool) -> SyntaxNode? {
    var pending = [tree.root]
    while let node = pending.popLast() {
        if matches(node) { return node }
        pending.append(contentsOf: node.nodes.reversed())
    }
    return nil
}
