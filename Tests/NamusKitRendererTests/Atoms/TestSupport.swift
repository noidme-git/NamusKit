import Foundation
import NamusKitCore
import Observation
import NamusKitLanguage
import NamusKitRendererTesting
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

// MARK: Registrations

/// What the tests register beside the renderer, as kits and an app would: the example apps' registrations
/// (NamusKitRendererTesting's `ExampleRegistrations`), an app's own tile, and a capability that saves a note.
enum TestRegistrations {
    /// The renderer's components with the example apps' and an app's own tile.
    static func adapters() throws -> ComponentAdapters {
        var adapters = try ExampleRegistrations.adapters()
        try adapters.add(ComponentAdapter(
            ComponentSchema(
                "app.Tile",
                properties: [.value("title", .text, isRequired: true)],
                accessibleName: .required(property: "title")
            )
        ) { node in
            Text(node.properties.text("title") ?? "")
        })
        return adapters
    }

    /// A capability that saves a note, recording its calls into `recorder`.
    static func noteSave(_ recorder: CapabilityRecorder) -> NamusKitLanguage.Capability {
        NamusKitLanguage.Capability(
            "note.save",
            parameters: [ParameterDeclaration("text", .string)],
            result: .integer,
            resultSensitivity: .followsArguments,
            effects: [.storage],
            trigger: .anyEvent
        ) { invocation in
            try await recorder.call("note.save", invocation.arguments)
        }
    }

    /// Every registration: the renderer's components through `adapters`, the example apps' with their capabilities
    /// recording into `recorder`, and the test's own.
    static func registry(
        adapters: ComponentAdapters,
        recorder: CapabilityRecorder,
        adding extra: @Sendable (inout Registry) -> Void = { _ in }
    ) -> Registry {
        var registry = ExampleRegistrations.registry(adapters: adapters) { name, arguments in
            try await recorder.call(name, arguments)
        }
        registry.add(noteSave(recorder))
        extra(&registry)
        return registry
    }
}

/// Records each capability call, and lets a test hold calls open or make them fail.
actor CapabilityRecorder {
    /// One call: the capability and its arguments.
    struct Call: Equatable {
        let name: String
        let arguments: [Identifier: Value]
    }

    private(set) var calls: [Call] = []
    private var failures: [String: any Error] = [:]
    private var holding: Set<String> = []
    private var held: [CheckedContinuation<Void, Never>] = []
    private var heldWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var result: Value = .null

    /// Makes calls of `name` throw `error`.
    func fail(_ name: String, with error: any Error = RecordedFailure()) { failures[name] = error }

    /// Holds calls of `name` open until ``release()``.
    func hold(_ name: String) { holding.insert(name) }

    /// Makes calls return `value`.
    func returns(_ value: Value) { result = value }

    /// Lets every held call finish.
    func release() {
        holding.removeAll()
        let waiting = held
        held.removeAll()
        for call in waiting { call.resume() }
    }

    /// How many calls are held open now.
    var heldCount: Int { held.count }

    /// Returns once `count` calls are held open.
    func waitUntilHeld(_ count: Int) async {
        guard held.count < count else { return }
        await withCheckedContinuation { heldWaiters.append((count, $0)) }
    }

    func call(_ name: String, _ arguments: [Identifier: Value]) async throws -> Value {
        calls.append(Call(name: name, arguments: arguments))
        if holding.contains(name) {
            await withCheckedContinuation { continuation in
                held.append(continuation)
                let ready = heldWaiters.filter { $0.count <= held.count }
                heldWaiters.removeAll { $0.count <= held.count }
                for waiter in ready { waiter.continuation.resume() }
            }
        }
        if let error = failures[name] { throw error }
        return result
    }

    struct RecordedFailure: Error {}
}

// MARK: Projects

/// A project held in memory, as path and JSON text, with a String Catalog of ``words``.
struct MiniProject {
    var files: [String: String]
    var words: [String: String] = ["home.title": "Home"]

    static let theme = #"""
    { "namus": "0.1", "kind": "theme", "id": "brand", "family": "solid", "brand": { "accent": "#1F7A6D" } }
    """#

    /// The manifest with `extra` members after the navigation, each written as `"key": value`.
    static func manifest(_ extra: String = "", navigation: String = #"{ "stack": { "root": "home" } }"#) -> String {
        """
        {
          "namus": "0.1", "kind": "app", "id": "test", "minimumRenderer": "0.1",
          "strings": { "table": "Namus", "locales": ["en"] },
          "theme": { "default": "brand" },
          "navigation": \(navigation)\(extra.isEmpty ? "" : ",")
          \(extra)
        }
        """
    }

    /// A screen's text: `extra` keys (each ending in a comma) before its body.
    static func screen(_ id: String, extra: String = "", body: String) -> String {
        """
        { "namus": "0.1", "kind": "screen", "id": "\(id)", "title": { "string": "home.title" }, \(extra) "body": \(body) }
        """
    }

    /// A project with one screen, `home`, holding `body` and `extra`, and a manifest with `manifest` members.
    static func home(manifest: String = "", extra: String = "", body: String) -> MiniProject {
        MiniProject(files: [
            "app.namus.json": Self.manifest(manifest),
            "themes/brand.namus.json": theme,
            "screens/home.namus.json": screen("home", extra: extra, body: body)
        ])
    }

    /// The project with the file at `path` holding `text`.
    func with(_ path: String, _ text: String) -> MiniProject {
        var project = self
        project.files[path] = text
        return project
    }

    /// The project with more words.
    func adding(words: [String: String]) -> MiniProject {
        var project = self
        project.words.merge(words) { _, new in new }
        return project
    }

    /// The files as an app's bundle holds them, with the catalog.
    var contents: [String: Data] {
        var contents = files.mapValues { Data($0.utf8) }
        contents["Namus.xcstrings"] = Data(catalog.utf8)
        return contents
    }

    /// The words as a string table.
    var strings: InMemoryStringTable {
        InMemoryStringTable(["en": words])
    }

    private var catalog: String {
        var strings: [String: Any] = [:]
        for (key, value) in words {
            strings[key] = ["localizations": ["en": ["stringUnit": ["state": "translated", "value": value]]]]
        }
        let catalog: [String: Any] = ["sourceLanguage": "en", "version": "1.0", "strings": strings]
        let data = (try? JSONSerialization.data(withJSONObject: catalog, options: [.sortedKeys])) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

// MARK: Loading

/// Loads projects through `AppLoader`, as an app does, from a bundle written to a temporary folder.
enum TestLoader {
    /// The app `contents` hold, validated against the renderer's components, `adapters` and the test registrations.
    /// The lock is written for the contents as they are.
    static func load(
        _ contents: [String: Data],
        adapters: ComponentAdapters,
        recorder: CapabilityRecorder = CapabilityRecorder(),
        adding extra: @Sendable (inout Registry) -> Void = { _ in }
    ) async throws -> ValidatedApp {
        var files = contents
        files[Lockfile.fileName] = nil
        files[Lockfile.fileName] = Lockfile().contents(for: files)
        let vocabulary = Vocabulary(
            registry: TestRegistrations.registry(adapters: adapters, recorder: recorder, adding: extra)
        )
        return try await TestBundle.load(files, vocabulary: vocabulary, clock: ManualClock())
    }
}

// MARK: Running

/// A running app for a test: the hosted app and its runtime, its log, its recorder and the links it opened.
@MainActor
struct TestRun {
    /// The hosted app the run was made through, as a host makes it, with its data wipe step.
    let hosted: HostedApp
    let runtime: AppRuntime
    let sink: InMemoryLogSink
    /// Wakes ``until(logged:)`` each time the run writes an entry.
    let signal: LogSignal
    let recorder: CapabilityRecorder
    let links: LinkRecorder
    /// The app's clock, which the test moves by hand.
    let clock: ManualClock

    /// The start of every test's clock: when the sample messages were sent, so they read as sent just now.
    nonisolated static let startDate = ChatContent.sentDate

    /// A log writing every level to `sink`, then to `signal` when there is one, with a redactor.
    static func log(_ sink: InMemoryLogSink, signal: LogSignal? = nil) -> Log {
        var destination: any LogSink = sink
        if let signal {
            destination = FanOutLogSink([sink, signal])
        }
        return Log(
            category: "app",
            sink: destination,
            minimumLevel: .debug,
            redactor: Redactor(salt: Data(0..<32)),
            now: { startDate }
        )
    }

    /// A run of `project`, with the configuration a test changes through `configure`.
    static func start(
        _ project: MiniProject,
        allowing allowed: Set<QualifiedName> = [],
        data: [QualifiedName: [DataSourceState]] = [:],
        keptState: (any KeyValueStore)? = nil,
        keptStateKey: String? = nil,
        limits: RendererLimits = .standard,
        configure: (inout RendererConfiguration) -> Void = { _ in },
        adding extra: @Sendable (inout Registry) -> Void = { _ in }
    ) async throws -> TestRun {
        try await start(
            contents: project.contents,
            strings: project.strings,
            allowing: allowed,
            data: data,
            keptState: keptState,
            keptStateKey: keptStateKey,
            limits: limits,
            configure: configure,
            adding: extra
        )
    }

    /// A run of the project `contents` holds.
    static func start(
        contents: [String: Data],
        strings: any StringTable,
        allowing allowed: Set<QualifiedName> = [],
        data: [QualifiedName: [DataSourceState]] = [:],
        keptState: (any KeyValueStore)? = nil,
        keptStateKey: String? = nil,
        limits: RendererLimits = .standard,
        configure: (inout RendererConfiguration) -> Void = { _ in },
        adding extra: @Sendable (inout Registry) -> Void = { _ in }
    ) async throws -> TestRun {
        let recorder = CapabilityRecorder()
        let adapters = try TestRegistrations.adapters()
        let app = try await TestLoader.load(contents, adapters: adapters, recorder: recorder, adding: extra)
        let sink = InMemoryLogSink()
        let signal = LogSignal()
        let links = LinkRecorder()
        let clock = ManualClock(startDate: startDate)
        var configuration = RendererConfiguration(
            adapters: adapters,
            capabilities: CapabilityPolicy(allowing: allowed),
            strings: strings,
            data: InMemoryDataSources(states: data),
            inAppLinks: links,
            keptState: keptState,
            keptStateKey: keptStateKey,
            limits: limits,
            clock: clock,
            startDate: startDate,
            log: log(sink, signal: signal)
        )
        // 0 keeps each whole wait, so a retry's wait reads the same on every run.
        configuration.randomUnit = { 0 }
        configure(&configuration)
        let hosted = HostedApp(app: app, configuration: configuration)
        let runtime = hosted.runtime(for: app)
        runtime.openOutside = { url in
            links.outside.append(url)
            return true
        }
        runtime.start()
        return TestRun(
            hosted: hosted,
            runtime: runtime,
            sink: sink,
            signal: signal,
            recorder: recorder,
            links: links,
            clock: clock
        )
    }

    /// The session of the screen on top, made and settled.
    func top() async throws -> ScreenSession {
        let instance = try #require(runtime.navigation.top)
        let session = try #require(runtime.prepare(instance))
        await session.settled()
        return session
    }

    /// The context of `session`.
    func context(_ session: ScreenSession?) -> ScreenContext {
        ScreenContext(runtime: runtime, session: session)
    }

    /// The node at `tokens` under `session`'s body, as `children`/`slots` steps.
    func node(_ tokens: [String], in session: ScreenSession) throws -> Node {
        var node = try #require(session.definition).body
        var index = 0
        while index + 1 < tokens.count {
            switch tokens[index] {
            case "children": node = node.children[try #require(Int(tokens[index + 1]))]
            default: node = try #require(node.slots[Identifier(stringLiteral: tokens[index + 1])])
            }
            index += 2
        }
        return node
    }

    /// What the renderer draws for the node at `tokens` under `session`'s body.
    func resolution(_ tokens: [String], in session: ScreenSession) throws -> NodeResolution {
        let path = JSONPointer(tokens: ["body"] + tokens)
        return context(session).resolve(try node(tokens, in: session), at: path, locals: LocalScope())
    }

    /// The node at `tokens` resolved, with its modifiers; nil when it's hidden or falls back.
    func resolve(_ tokens: [String], in session: ScreenSession) throws -> (ResolvedNode, ResolvedModifiers)? {
        guard case .component(let resolved, let modifiers) = try resolution(tokens, in: session) else { return nil }
        return (resolved, modifiers)
    }

    /// Starts the list `node` holds for `event` in `session`, as its component would; nil when it holds none or the
    /// list was dropped because the same event still runs.
    func start(
        _ event: Identifier,
        on node: ResolvedNode,
        in session: ScreenSession?,
        isUserAction: Bool = true
    ) -> Task<Void, Never>? {
        guard let list = node.node.events[event] else { return nil }
        return runtime.runner.perform(
            list,
            event: event.rawValue,
            at: node.path.description,
            locals: node.locals,
            in: session,
            isUserAction: isUserAction
        )
    }

    /// Runs the list `node` holds for `event` in `session` and waits for it to end. Returns whether it ran.
    @discardableResult
    func run(
        _ event: Identifier,
        on node: ResolvedNode,
        in session: ScreenSession?,
        isUserAction: Bool = true
    ) async -> Bool {
        guard let task = start(event, on: node, in: session, isUserAction: isUserAction) else { return false }
        await task.value
        return true
    }

    /// Returns once `condition` holds, woken by the observed state it reads changing, never by polling. A condition
    /// on state nothing observes never wakes: wait for what the run logs with ``until(logged:)`` instead.
    func until(_ condition: @escaping @MainActor () -> Bool) async {
        await TestRun.until(condition)
    }

    /// Returns once `condition` holds, woken by the observed state it reads changing. A wait the suite's time limit
    /// cancels returns at once, so the expectations after it fail instead of the run hanging.
    static func until(_ condition: @escaping @MainActor () -> Bool) async {
        for await holds in Observations(condition) where holds {
            return
        }
    }

    /// Returns once the run has written an entry `matches` picks, woken by each entry it writes, never by polling.
    func until(logged matches: (LogEntry) -> Bool) async {
        await signal.wait(for: matches, in: sink)
    }

    /// The entries the run wrote under `category`.
    func entries(_ category: String) -> [LogEntry] {
        sink.entries.filter { $0.category == category }
    }
}

/// A log sink that keeps nothing: each entry written beside an in-memory sink wakes the waits on that sink, so a test
/// waits for an entry instead of polling for it.
final class LogSignal: LogSink {
    /// One element for each entry written since the signal was made, kept until a wait takes it.
    private let written: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        (written, continuation) = AsyncStream.makeStream()
    }

    func record(_ entry: LogEntry) {
        continuation.yield()
    }

    /// Returns once `sink`, which takes each entry before this signal does, holds one `matches` picks. A wait the
    /// suite's time limit cancels returns at once, so the expectations after it fail instead of the run hanging.
    @MainActor
    func wait(for matches: (LogEntry) -> Bool, in sink: InMemoryLogSink) async {
        guard !sink.entries.contains(where: matches) else { return }
        for await _ in written where sink.entries.contains(where: matches) {
            return
        }
    }
}

/// Records the links opened in the app and outside it.
@MainActor
final class LinkRecorder: InAppLinkOpener {
    var inside: [URL] = []
    var outside: [URL] = []
    var opensInside = true

    func open(_ url: URL) async -> Bool {
        inside.append(url)
        return opensInside
    }
}
