import NamusSyntax
import Testing
@testable import NamusCheck

/// What the checked model keeps for lowering (spec 9.2): what each name, path and callee resolves to, one case for
/// each row of 9.2's table of names, at the node lowering reads, so lowering never binds a name again.
struct CheckedModelTests {
    /// A name or a path that the model resolves: the first node of a kind with a text, in the order of the source.
    struct Row: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// The node's kind.
        let kind: SyntaxKind
        /// The node's text.
        let text: String
        /// What the model keeps at it.
        let expected: Resolution

        init(_ description: String, _ kind: SyntaxKind, _ text: String, _ expected: Resolution) {
            testDescription = description
            self.kind = kind
            self.text = text
            self.expected = expected
        }
    }

    /// The corpus manifest, with a state, the settings file `remote` and the capability `permission.request`.
    private static let manifest = corpusManifest.replacing(
        "  theme: \"plain\"\n",
        with: "  settings: \"remote\"\n  theme: \"plain\"\n\n  needs permission.request\n\n"
            + "  state unread: integer plain = 0\n"
    )

    /// A screen that reads a name of each kind.
    private static let feed = """
        screen Feed(topic: string plain) {
          state shown: bool plain = false
          state offline: bool plain = false
          source posts: loadable<list<string>> = feeds.posts()

          action ask() {
            do {
              let granted = try await permission.request("camera")
              shown = granted
            } catch failure {
              offline = failure.kind == .offline
            }
          }

          body {
            VStack {
              match posts {
                case .loading => ProgressView()
                case .empty => Text(verbatim("None"))
                case .failed(kind) => Banner("Failed", tone: kind == .offline ? .warning : .danger)
                case .loaded(rows) =>
                  List {
                    for row, position in rows key row {
                      if position > 0 && any(rows, other => other == row) && posts.hasMore {
                        Text("{row} {position}")
                      }
                    }
                  }
              }
              if app.unread > 0 && env.isOnline && settings.region == topic && shown {
                Button("Ask") {
                  on tap { ask() }
                }
              }
            }
          }
        }

        """

    /// The project the rows are read from.
    private static let project = checked(withCorpus([
        "app.nms": manifest,
        "remote.namus.json": "{\"values\": {\"region\": {\"type\": \"string\"}}}",
        "feeds.nms": feeds,
        "Feed.nms": feed
    ]))

    /// The rows of 9.2, in its order, then what calls and views name.
    static let rows: [Row] = [
        Row("a parameter", .nameExpression, "topic", .parameter("topic")),
        Row("a state of the screen", .nameExpression, "shown", .state("shown")),
        Row("a state of the manifest, as app.s", .memberExpression, "app.unread", .appState("unread")),
        Row("a source's status", .memberExpression, "posts.hasMore", .sourceStatus(source: "posts", field: "hasMore")),
        Row("the payload name of .loaded", .nameExpression, "rows", .loadedPayload(source: "posts")),
        Row("the payload name of .failed", .nameExpression, "kind", .failedPayload(source: "posts")),
        Row("a value of the settings file", .memberExpression, "settings.region", .setting("region")),
        Row("a value of env", .memberExpression, "env.isOnline", .environment("isOnline")),
        Row("the element name of a for", .nameExpression, "row", .forElement("row")),
        Row("the position name of a for", .nameExpression, "position", .forPosition),
        Row("a lambda's parameter", .nameExpression, "other", .lambdaParameter),
        Row("the result name of a let", .nameExpression, "granted", .letResult),
        Row("the name of a catch", .nameExpression, "failure", .catchName),
        Row("a source read whole", .nameExpression, "posts", .source("posts")),
        Row("a field of a built-in value", .memberExpression, "failure.kind", .field("kind")),
        Row("an enumeration's case", .implicitMemberExpression, ".offline", .enumerationCase("offline")),
        Row("a built-in function", .nameExpression, "any", .function("any")),
        Row("a built-in effect", .memberExpression, "permission.request", .effect("permission.request")),
        Row("an endpoint", .memberExpression, "feeds.posts", .endpoint(library: "feeds", name: "posts")),
        Row("an action", .nameExpression, "ask", .action("ask")),
        Row("an atom", .callee, "Banner", .atom("Banner"))
    ]

    @Test func theProjectIsAccepted() {
        #expect(Self.project.firstError.map(written) == nil)
    }

    @Test(arguments: rows)
    func theModelKeepsWhatANameResolvesTo(_ row: Row) throws {
        let tree = try #require(Self.project.sources.first { $0.source.path == "Feed.nms" })
        let node = try #require(firstNode(in: tree) { $0.kind == row.kind && $0.text == row.text })
        #expect(Self.project.model.resolutions[CheckedModel.NodeID(node, in: tree)] == row.expected)
    }

    @Test func theModelKeepsWhatEachNameOfAnInterpolationResolvesTo() throws {
        let interpolations = Self.project.model.interpolations
        let start = try #require(Self.feed.utf8.firstRange(of: "\"{row} {position}\"".utf8)).lowerBound
        let offset = Self.feed.utf8.distance(from: Self.feed.utf8.startIndex, to: start)
        #expect(interpolations[CheckedModel.TextID(file: "Feed.nms", offset: offset + 2)] == .forElement("row"))
        #expect(interpolations[CheckedModel.TextID(file: "Feed.nms", offset: offset + 8)] == .forPosition)
    }

    @Test func theModelKeepsACapabilityByItsQualifiedName() throws {
        var vocabulary = Vocabulary.conformance
        vocabulary.capabilities = [Vocabulary.Capability("clock.read")]
        let manifest = corpusManifest.replacing(
            "  theme: \"plain\"\n", with: "  theme: \"plain\"\n\n  needs clock.read\n"
        )
        let clock = "screen Clock() {\n  on appear {\n    try await clock.read()\n  }\n\n  body {\n"
            + "    Text(\"Clock\")\n  }\n}\n"
        let project = checked(withCorpus(["app.nms": manifest, "Clock.nms": clock]), vocabulary: vocabulary)
        #expect(project.firstError.map(written) == nil)
        let tree = try #require(project.sources.first { $0.source.path == "Clock.nms" })
        let callee = try #require(firstNode(in: tree) { $0.kind == .memberExpression && $0.text == "clock.read" })
        #expect(project.model.resolutions[CheckedModel.NodeID(callee, in: tree)] == .capability("clock.read"))
    }

    @Test func aStateOfTheManifestReadInsideTheManifestIsAnAppState() throws {
        let manifest = corpusManifest.replacing("  root: Home()\n", with: "").replacing(
            "  theme: \"plain\"\n",
            with: "  theme: \"plain\"\n\n  state unread: integer plain = 0\n\n  tab home {\n    title: \"Home\"\n"
                + "    systemImage: \"house\"\n    root: Home()\n    badge: unread\n  }\n\n  tab more {\n"
                + "    title: \"More\"\n    systemImage: \"ellipsis\"\n    root: Home()\n  }\n"
        )
        let project = checked(withCorpus(["app.nms": manifest]))
        #expect(project.firstError.map(written) == nil)
        let tree = try #require(project.sources.first { $0.source.path == "app.nms" })
        let node = try #require(firstNode(in: tree) { $0.kind == .nameExpression && $0.text == "unread" })
        #expect(project.model.resolutions[CheckedModel.NodeID(node, in: tree)] == .appState("unread"))
    }
}
