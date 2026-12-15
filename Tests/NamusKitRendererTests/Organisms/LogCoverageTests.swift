import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRendererTesting
import NamusKitTesting
import SwiftUI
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
///   `RendererLimits`, `FallbackReason`, `Refusal`, `DataSourceState` and `DataSourceRequest` are values.
/// - `ValueCoercion`, `WordsFormatter`, `TypeCatalog`, `StandardComponent`, `ThemeBuilder`, `PersistedState` and
///   `LogThrottle` are pure: their callers log what they decide (`StateStore`, `ScreenContext`, `AppRuntime`).
/// - `BundleStringTable`, `InMemoryStringTable` and `InMemoryDataSources` answer lookups; a missing word or source
///   shows as the node's fallback, which is logged.
/// - The views (`NodeView`, `ScreenView`, `AppHost`, the component views) never log from a body: their `onAppear` and
///   `onChange` call the context's and runtime's reports, covered here.
/// - `RendererLimits`, `CapabilityPolicy` and `RendererConfiguration` are settings; what they decide is logged by the
///   runner, the store and the navigation that apply them.
/// - `ForEachContent` is a value, `RunningList` a flag and `RunBudget` a count of a run's actions and time: the view
///   reports the rows dropped, and the runner each list that turns leaving, each thing a leaving list may not do, and
///   each run its budget ends.
/// - The bounds and seams added for run time are listed in `LogCoverageTests+Runtime.swift`.
/// - `RouteLinkOpener` hands links to NamusKitApp's `AppModel`, which writes each one it opens or refuses under
///   "app.routes"; the runner writes each in-app link that didn't open.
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
        await run.recorder.returns(.integer(1))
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
        let hosted = HostedApp(configuration: configuration, defaultKeptStateKey: "renderer.state.test")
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
        _ = HostedApp(app: app, configuration: configuration)
        #expect(sink.entries.contains {
            $0.level == .notice && $0.category == "renderer.host" && $0.message == "Ready to run the app test: 1 screen(s)"
        })
    }

    @Test func linkAndCapabilityRefusalsAreLoggedByReason() async throws {
        let run = try await TestRun.start(ActionsFixture.project, allowing: ActionsFixture.everything)
        let session = try await run.top()
        let buttons = try (0..<6).map { try #require(try run.resolve(["children", String($0)], in: session)).0 }
        await run.run("tap", on: buttons[2], in: session, isUserAction: false)
        await run.run("tap", on: buttons[0], in: session, isUserAction: false)
        await run.recorder.hold("message.send")
        let held = try #require(run.start("tap", on: buttons[0], in: session))
        await run.recorder.waitUntilHeld(1)
        await run.run("tap", on: buttons[5], in: session)
        await run.recorder.release()
        #expect(await run.ended(held))
        run.links.opensInside = false
        await run.run("tap", on: buttons[3], in: session)
        expectEntry(run, .warning, "renderer.actions", "Refused link.open: notUserAction")
        expectEntry(run, .warning, "renderer.actions", "Refused message.send: notUserAction")
        expectEntry(run, .warning, "renderer.actions", "Refused message.send: busy")
        expectEntry(run, .error, "renderer.actions", "link.open failed: no route opened the link order")
        expectClean(run)
    }

    @Test func aListLeavingItsScreenLogsWhatItSkips() async throws {
        let run = try await TestRun.start(LifetimeTests.project)
        run.runtime.navigation.push(ScreenInstance(screen: "next"))
        let session = try await run.top()
        let goesBack = try #require(try run.resolve(["children", "2"], in: session)).0
        await run.run("tap", on: goesBack, in: session)
        await run.runtime.runner.start(.disappear, of: session)?.value
        expectEntry(run, .debug, "renderer.actions", "The list took its own screen away: the rest runs as the screen leaves")
        expectEntry(run, .warning, "renderer.actions", "Skipped navigating: the list runs as its screen leaves")
        expectEntry(run, .warning, "renderer.actions", "Skipped the alert bye: its list runs as its screen leaves")
        expectEntry(run, .debug, "renderer.actions", "Didn't say an action failed: its list runs as its screen leaves")
        expectClean(run)
    }

    @Test func keptStateThatNoLongerFitsOrCantBeReadIsLogged() async throws {
        let kept = InMemoryKeyValueStore()
        let key = "renderer.state.test"
        kept.save(Data(#"{"count":99}"#.utf8), to: key)
        let dropped = try await TestRun.start(StateFixture.project, keptState: kept, keptStateKey: key)
        expectEntry(dropped, .warning, "renderer.state", "Dropped 1 kept value(s)")
        kept.save(Data("{ broken".utf8), to: key)
        let unreadable = try await TestRun.start(StateFixture.project, keptState: kept, keptStateKey: key)
        expectEntry(unreadable, .warning, "renderer.state", "Couldn't read the kept app state")
        expectClean(dropped)
        expectClean(unreadable)
    }

    @Test func theRuntimeLogsItsStartStopAndSessions() async throws {
        let project = Self.project.with("screens/next.namus.json", MiniProject.screen("next", body: #"{ "type": "Spacer" }"#))
        let run = try await TestRun.start(project)
        let next = ScreenInstance(screen: "next")
        run.runtime.navigation.push(next)
        run.runtime.prepare(next)
        run.runtime.navigation.back()
        run.runtime.releaseSessions()
        run.runtime.stop()
        expectEntry(run, .debug, "renderer", "Started")
        expectEntry(run, .debug, "renderer", "Made the session of screen next")
        expectEntry(run, .debug, "renderer", "Let go of the session of screen next")
        expectEntry(run, .debug, "renderer", "Stopped")
        expectClean(run)
    }

    @Test func dataReloadFailuresAndReloadsWithNoSourceAreLogged() async throws {
        let contents = try ExampleProjects.contents("shop")
        let app = try await TestLoader.load(contents, adapters: try TestRegistrations.adapters())
        let sink = InMemoryLogSink()
        let runtime = HostedApp(app: app, configuration: RendererConfiguration(
            adapters: try TestRegistrations.adapters(),
            strings: try ExampleProjects.strings(contents),
            data: FailingDataSources(),
            clock: ManualClock(startDate: TestRun.startDate),
            log: TestRun.log(sink)
        )).runtime(for: app)
        runtime.start()
        let top = try #require(runtime.navigation.top)
        let session = try #require(runtime.prepare(top))
        await runtime.runner.retry("products", in: session)?.value
        await runtime.runner.retry("missing", in: session)?.value
        #expect(sink.entries.contains { $0.level == .error && $0.category == "renderer.data" && $0.message.hasPrefix("Source products failed to reload") })
        #expect(sink.entries.contains { $0.level == .warning && $0.category == "renderer.data" && $0.message == "Source missing can't reload: it isn't listening" })
    }

    @Test func aWipeIsLogged() async throws {
        let sink = InMemoryLogSink()
        let kept = InMemoryKeyValueStore()
        let module = AppHostModule(configuration: RendererConfiguration(keptState: kept, clock: ManualClock(), log: TestRun.log(sink)))
        let app = try await TestLoader.load(StateFixture.project.contents, adapters: try TestRegistrations.adapters())
        await module.app.load { () async throws(LanguageError) -> ValidatedApp in app }
        let runtime = module.app.runtime(for: app)
        runtime.appState.set(.integer(4), at: "count")
        module.app.eraseKeptState()
        let nothing = HostedApp(app: app, configuration: RendererConfiguration(clock: ManualClock(), log: TestRun.log(sink)))
        nothing.eraseKeptState()
        #expect(sink.entries.contains { $0.level == .info && $0.category == "renderer.host" && $0.message == "Erased the kept app state, and started the app over in 1 host(s)" })
        #expect(sink.entries.contains { $0.level == .info && $0.category == "renderer.state" && $0.message == "Forgot the kept app state: 1 value(s) back to their initial ones" })
        #expect(sink.entries.contains { $0.level == .debug && $0.category == "renderer.host" && $0.message.hasPrefix("Nothing to erase: no app state is kept") })
    }

    @Test func refusedAdaptersAreLogged() throws {
        let sink = InMemoryLogSink()
        var adapters = ComponentAdapters(log: TestRun.log(sink))
        let tile = ComponentAdapter(ComponentSchema("app.Tile", properties: [])) { _ in Text("Tile") }
        try adapters.add(tile)
        #expect(throws: RendererError.self) { try adapters.add(tile) }
        #expect(throws: RendererError.self) { try adapters.add(ComponentAdapter(ComponentSchema("ForEach", properties: [])) { _ in Text("") }) }
        #expect(sink.entries.contains { $0.level == .debug && $0.category == "renderer.adapters" && $0.message == "Added an adapter for app.Tile" })
        #expect(sink.entries.filter { $0.level == .warning && $0.category == "renderer.adapters" }.count == 2)
    }
}

/// A loader whose sources report a failure and whose reloads throw, for the error paths.
final class FailingDataSources: DataSourceLoader, Sendable {
    struct Failure: Error {}

    func states(of request: DataSourceRequest) -> AsyncStream<DataSourceState> {
        AsyncStream { $0.yield(.failed()) }
    }

    func reload(_ request: DataSourceRequest) async throws { throw Failure() }

    func loadMore(_ request: DataSourceRequest) async throws { throw Failure() }
}
