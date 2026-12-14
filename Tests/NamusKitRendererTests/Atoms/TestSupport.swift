import Foundation
import NamusKitCore
import Observation
import NamusKitLanguage
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

// MARK: Registrations

/// What the tests and the two example projects register beside the renderer, as kits and an app would: two
/// example-only components, three capabilities, two providers and a shop's own enumeration.
enum TestRegistrations {
    /// Whether a product can be had: a shop's own enumeration, registered with the component that shows it.
    static let availability = EnumerationType(
        "Availability",
        cases: ["inStock", "limited", "outOfStock", "unavailableHere"]
    )

    /// The adapters for the example-only components: a product's image, drawn as a placeholder (tests load no
    /// images), and its availability, drawn with NamusKitUI's stock status; and an app's own tile.
    static func adapters() throws -> ComponentAdapters {
        var adapters = ComponentAdapters()
        try adapters.add(ComponentAdapter(
            ComponentSchema("ProductImage", properties: [.value("image", .image, isRequired: true)])
        ) { node in
            let label: String? = if case .record(let image)? = node.properties["image"],
                                    case .string(let text)? = image["label"] { text } else { nil }
            ImagePlaceholder(.empty, accessibilityLabel: label.map { Text($0) })
        })
        try adapters.add(ComponentAdapter(
            ComponentSchema(
                "AvailabilityText",
                properties: [.value("status", .named("Availability"), isRequired: true)]
            )
        ) { node in
            if let status = StandardValues.stockStatus(node.properties.string("status"), remaining: nil) {
                StockStatusText(status)
            }
        })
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

    /// The capabilities, each recording its calls into `recorder`.
    static func capabilities(_ recorder: CapabilityRecorder) -> [NamusKitLanguage.Capability] {
        [
            NamusKitLanguage.Capability(
                "message.send",
                parameters: [
                    ParameterDeclaration("conversationID", .id),
                    ParameterDeclaration("text", .string, isSensitive: true)
                ],
                effects: [.communication]
            ) { invocation in
                try await recorder.call("message.send", invocation.arguments)
            },
            NamusKitLanguage.Capability(
                "conversation.markRead",
                parameters: [ParameterDeclaration("conversationID", .id)],
                effects: [.storage],
                trigger: .anyEvent
            ) { invocation in
                try await recorder.call("conversation.markRead", invocation.arguments)
            },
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
        ]
    }

    static let conversationRow = RecordType("ConversationRow", fields: [
        RecordType.Field("id", .id),
        RecordType.Field("title", .string, isSensitive: true),
        RecordType.Field("colorSeed", .string),
        RecordType.Field("isGroup", .bool),
        RecordType.Field("lastText", .optional(.string), isSensitive: true),
        RecordType.Field("lastDate", .optional(.date)),
        RecordType.Field("lastStatus", .optional(.named("DeliveryStatus"))),
        RecordType.Field("unreadCount", .integer),
        RecordType.Field("isMuted", .bool),
        RecordType.Field("isPinned", .bool)
    ])

    static let messageRow = RecordType("MessageRow", fields: [
        RecordType.Field("id", .id),
        RecordType.Field("text", .string, isSensitive: true),
        RecordType.Field("isOutgoing", .bool),
        RecordType.Field("sentDate", .date),
        RecordType.Field("status", .optional(.named("DeliveryStatus"))),
        RecordType.Field("isEdited", .bool)
    ])

    /// The message providers the chat example reads. The renderer asks its own data loader, so their feeds are
    /// never read here.
    static let providers: [DataProvider] = [
        DataProvider("messages.conversations", item: conversationRow, isLive: true) { _ in
            AsyncThrowingStream { $0.finish() }
        },
        DataProvider(
            "messages.timeline",
            parameters: [ParameterDeclaration("conversationID", .id)],
            item: messageRow,
            isLive: true,
            isPaged: true
        ) { _ in
            AsyncThrowingStream { $0.finish() }
        }
    ]

    /// Every registration: the renderer's components through `adapters`, and the test's own.
    static func registry(
        adapters: ComponentAdapters,
        recorder: CapabilityRecorder,
        adding extra: @Sendable (inout Registry) -> Void = { _ in }
    ) -> Registry {
        var registry = Registry()
        adapters.register(into: &registry)
        registry.add(availability)
        for capability in capabilities(recorder) { registry.add(capability) }
        for provider in providers { registry.add(provider) }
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

/// The example projects in docs/namus/examples, read as files.
enum ExampleProjects {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Atoms
        .deletingLastPathComponent() // NamusKitRendererTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The examples' names.
    static let names = ["shop", "chat"]

    /// The files of the example `name`, by path in its folder.
    static func contents(_ name: String) throws -> [String: Data] {
        let folder = root.appending(path: "docs/namus/examples").appending(path: name)
        var contents: [String: Data] = [:]
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = enumerator?.nextObject() as? URL {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count + 1))
            contents[path] = try Data(contentsOf: url)
        }
        return contents
    }

    /// The example's words, read from its String Catalog, in every locale it translates into.
    ///
    /// An in-memory table holds one format a key, with no plural rules, so a key that varies (by plural, by device)
    /// is read in its `other` form, the one every variation has.
    static func strings(_ contents: [String: Data]) throws -> InMemoryStringTable {
        let catalog = try #require(contents["Namus.xcstrings"])
        let object = try #require(try JSONSerialization.jsonObject(with: catalog) as? [String: Any])
        let strings = object["strings"] as? [String: Any] ?? [:]
        var formats: [String: [String: String]] = [:]
        for (key, entry) in strings {
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
            for (locale, localization) in localizations {
                if let value = format(of: localization) { formats[locale, default: [:]][key] = value }
            }
        }
        return InMemoryStringTable(formats)
    }

    /// The format a localization (or one of its variations) holds: its string unit, or its variations' `other` form.
    private static func format(of localization: Any) -> String? {
        guard let members = localization as? [String: Any] else { return nil }
        if let unit = members["stringUnit"] as? [String: Any], let value = unit["value"] as? String { return value }
        let variations = members["variations"] as? [String: Any] ?? [:]
        for kind in variations.keys.sorted() {
            if let other = (variations[kind] as? [String: Any])?["other"], let value = format(of: other) { return value }
        }
        return nil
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
        let root = FileManager.default.temporaryDirectory.appending(path: "renderer-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: AppLoader.defaultFolder)
        for (path, data) in files {
            let url = folder.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url)
        }
        let bundle = try #require(Bundle(url: root))
        let vocabulary = Vocabulary(
            registry: TestRegistrations.registry(adapters: adapters, recorder: recorder, adding: extra)
        )
        let loader = AppLoader(vocabulary: vocabulary, configuration: .debug, clock: ManualClock())
        return try await loader.load(from: bundle)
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

    /// The start of every test's clock.
    nonisolated static let startDate = Date(timeIntervalSince1970: 1_767_225_600)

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

/// A record of an example's product, as the shop's `Product` type describes it.
enum ShopContent {
    static func product(title: Value = .string("Steel bottle"), rating: Value = .null) -> Value {
        var fields: [String: Value] = [
            "id": .string("p-1"),
            "brand": .string("Brand"),
            "image": .null,
            "price": .money(amount: Decimal(string: "499.00") ?? 0, currencyCode: "INR"),
            "originalPrice": .money(amount: Decimal(string: "599.00") ?? 0, currencyCode: "INR"),
            "rating": rating,
            "stock": .record(["status": .string("inStock"), "remaining": .null, "isAvailable": .bool(true)])
        ]
        fields["title"] = title == .null ? nil : title
        return .record(fields)
    }

    static let rows: Value = .list([
        .record(["id": .string("p-1"), "title": .string("Steel bottle"),
                 "price": .money(amount: Decimal(string: "499.00") ?? 0, currencyCode: "INR")]),
        .record(["id": .string("p-2"), "title": .string("Lunch box"),
                 "price": .money(amount: Decimal(string: "0") ?? 0, currencyCode: "INR")])
    ])
}

/// Records of the chat example's providers.
enum ChatContent {
    static let conversations: Value = .list([
        .record([
            "id": .string("c-1"), "title": .string("Family"), "colorSeed": .string("c-1"), "isGroup": .bool(true),
            "lastText": .string("See you soon"), "lastDate": .date(TestRun.startDate),
            "lastStatus": .string("read"), "unreadCount": .integer(2), "isMuted": .bool(false),
            "isPinned": .bool(true)
        ])
    ])

    static let timeline: Value = .list([
        .record([
            "id": .string("m-1"), "text": .string("Hello"), "isOutgoing": .bool(false),
            "sentDate": .date(TestRun.startDate), "status": .null, "isEdited": .bool(false)
        ]),
        .record([
            "id": .string("m-2"), "text": .string("Hi there"), "isOutgoing": .bool(true),
            "sentDate": .date(TestRun.startDate), "status": .string("delivered"), "isEdited": .bool(false)
        ])
    ])
}
