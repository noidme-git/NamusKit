import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// Every operation of this kit that changes state, decides, does I/O or fails writes to the log it's given: at the
/// level docs/KITS.md sets, under "renderer" and its parts, and never with what a person wrote or content says.
///
/// The project and content below hold text a person could have written ("Ada", a message, a product id, a price),
/// and each test checks that no message shows it.
///
/// Types that don't log, and why:
/// - `ResolvedProperties`, `ResolvedNode`, `ComponentAdapter`, `NativeScreenAdapter`, `CapabilityPolicy`,
///   `RendererLimits`, `FallbackReason`, `Refusal`, `SourceState` and `SourceRequest` are values.
/// - `ValueCoercion`, `WordsFormatter`, `TypeCatalog`, `StandardComponent`, `ThemeBuilder` and `PersistedState` are
///   pure: their callers log what they decide (`StateStore`, `ScreenContext`, `AppRuntime`).
/// - `ComponentAdapters` only collects registrations; NamusKitLanguage's `Vocabulary` logs refused ones.
/// - `BundleStringTable`, `InMemoryStringTable` and `InMemoryDataSources` answer lookups; a missing word or source
///   shows as the node's fallback, which is logged.
/// - The views (`NodeView`, `ScreenView`, `AppHost`, the component views) never log from a body: their `onAppear`
///   calls the context's and runtime's reports, covered here.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    /// Text the messages must never show.
    let personal = ["Ada", "Hello", "secret", "p-1", "499", "Steel bottle"]

    static let project = MiniProject.home(
        manifest: #""capabilities": ["message.send", "note.save"]"#,
        extra: #""state": { "draft": { "type": "string", "initial": "secret", "sensitive": true, "maxLength": 10 } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "verbatim": "Ada" } }, "on": { "tap": [
            { "do": "message.send", "with": { "conversationID": "c-1", "text": { "=": "screen.draft" } } } ] } },
          { "type": "Button", "props": { "title": { "verbatim": "Ada" } }, "on": { "tap": [
            { "do": "note.save", "with": { "text": "Hello" } } ] } },
          { "type": "Text", "props": { "text": { "verbatim": "Ada" } } }
        ] }
        """#
    )

    /// Expects no entry to show personal text, and every entry to be under "renderer".
    func expectClean(_ run: TestRun, sourceLocation: SourceLocation = #_sourceLocation) {
        for entry in run.sink.entries {
            #expect(entry.category.hasPrefix("renderer"), "\(entry.message)", sourceLocation: sourceLocation)
            for text in personal {
                #expect(!entry.message.contains(text), "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    /// Expects an entry at `level` under `category` whose message starts with `prefix`.
    func expectEntry(
        _ run: TestRun,
        _ level: LogLevel,
        _ category: String,
        _ prefix: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = run.sink.entries.contains {
            $0.level == level && $0.category == category && $0.message.hasPrefix(prefix)
        }
        #expect(found, "No \(level) \(category) \(prefix): \(run.sink.entries.map(\.message))", sourceLocation: sourceLocation)
    }

    @Test func stateWritesAndRefusalsAreLogged() async throws {
        let run = try await TestRun.start(Self.project)
        let session = try await run.top()
        session.store.set(.string("Hello"), at: "draft")
        session.store.set(.string("Hello Ada, a secret"), at: "draft")
        session.store.reset("draft")
        expectEntry(run, .debug, "renderer.state", "Set screen.draft")
        expectEntry(run, .warning, "renderer.state", "Refused a write to screen.draft: length")
        expectEntry(run, .debug, "renderer.state", "Reset screen.draft")
        expectClean(run)
    }

    @Test func actionsRunRefusedSucceededAndFailedAreLogged() async throws {
        let run = try await TestRun.start(Self.project, allowing: ["note.save"])
        let session = try await run.top()
        let send = try #require(try run.resolve(["children", "0"], in: session)).0
        let save = try #require(try run.resolve(["children", "1"], in: session)).0
        await run.run("tap", on: send, in: session)
        await run.run("tap", on: save, in: session)
        await run.recorder.fail("note.save")
        await run.run("tap", on: save, in: session)
        expectEntry(run, .info, "renderer.actions", "Ran tap on /body/children/0: 1 action(s)")
        expectEntry(run, .warning, "renderer.actions", "Refused message.send: notAllowed")
        expectEntry(run, .info, "renderer.actions", "note.save succeeded")
        expectEntry(run, .error, "renderer.actions", "note.save failed")
        expectClean(run)
    }

    @Test func screensAndNavigationAreLogged() async throws {
        let project = Self.project.with(
            "screens/next.namus.json",
            MiniProject.screen("next", extra: #""params": { "name": "string" },"#, body: #"{ "type": "Spacer" }"#)
        )
        let run = try await TestRun.start(project)
        let next = ScreenInstance(screen: "next", arguments: ["name": .string("Ada")])
        run.runtime.noteScreen(try #require(run.runtime.navigation.top), isShown: true)
        run.runtime.navigation.push(next)
        run.runtime.noteScreen(next, isShown: true)
        run.runtime.navigation.back()
        run.runtime.navigation.back()
        expectEntry(run, .notice, "renderer.screens", "Showed screen home")
        expectEntry(run, .notice, "renderer.navigation", "Navigated from home to next by push")
        expectEntry(run, .notice, "renderer.navigation", "Navigated from next to home by back")
        expectEntry(run, .debug, "renderer.navigation", "Nothing to do for back")
        expectClean(run)
    }

    @Test func fallbacksAndDroppedRowsAreLoggedByPathOnceAMinute() async throws {
        let run = try await TestRun.start(Self.project)
        let session = try await run.top()
        let context = run.context(session)
        let path = JSONPointer(tokens: ["body", "children", "2"])
        context.reportFallback(.propertyUnavailable("text"), at: path)
        context.reportFallback(.propertyUnavailable("text"), at: path)
        context.reportDroppedRows(2, at: path)
        context.reportDroppedRows(0, at: JSONPointer(tokens: ["body"]))
        let nodes = run.entries("renderer.nodes")
        #expect(nodes.map(\.message) == [
            "Drew a fallback for /body/children/2: propertyUnavailable",
            "Dropped 2 row(s) of /body/children/2: no key, a repeated key, or too many"
        ])
        #expect(nodes.allSatisfy { $0.level == .warning })
        expectClean(run)
    }

    @Test func aThemeThatIsntAChoiceIsRefusedAndLogged() async throws {
        let run = try await TestRun.start(Self.project)
        #expect(!run.runtime.chooseTheme("other"))
        expectEntry(run, .warning, "renderer", "Refused the theme other")
        expectClean(run)
    }

    @Test func sourcesAreLoggedByNameAndPhase() async throws {
        let contents = try ExampleProjects.contents("shop")
        let run = try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            data: ["shop.products": [.loading, .loaded(ShopContent.rows)]]
        )
        _ = try await run.top()
        let product = ScreenInstance(screen: "product", arguments: ["productID": .string("p-1")])
        run.runtime.navigation.push(product)
        _ = try await run.top()
        expectEntry(run, .debug, "renderer.data", "Source products is loaded")
        expectEntry(run, .debug, "renderer.data", "Source product is failed")
        expectClean(run)
    }

    @Test func theHostLogsLoadingAndFailing() async throws {
        let sink = InMemoryLogSink()
        let configuration = RendererConfiguration(clock: ManualClock(), log: TestRun.log(sink))
        let hosted = HostedApp(configuration: configuration)
        await hosted.load { () async throws(LanguageError) -> ValidatedApp in
            throw LanguageError.invalid([])
        }
        guard case .failed = hosted.phase else {
            Issue.record("A load that threw didn't fail")
            return
        }
        #expect(sink.entries.contains { $0.level == .error && $0.category == "renderer.host" })
        let app = try await TestLoader.load(Self.project.contents, adapters: try TestRegistrations.adapters())
        await hosted.load { () async throws(LanguageError) -> ValidatedApp in app }
        guard case .ready(_, let attempt) = hosted.phase else {
            Issue.record("A load that returned isn't ready")
            return
        }
        #expect(attempt == 1)
        #expect(sink.entries.contains {
            $0.level == .notice && $0.category == "renderer.host" && $0.message == "Loaded the app test: 1 screen(s)"
        })
    }
}
