import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting
import NamusKitTesting
import NamusKitUI
import Testing

/// One screen of an example app, with what it's shown with.
struct ExampleScreen: CustomTestStringConvertible, Sendable {
    let example: String
    let screen: Identifier
    let arguments: [Identifier: Value]
    let sensitiveArguments: Set<Identifier>

    var testDescription: String { "\(example)/\(screen)" }
    /// The file its outlines are pinned in.
    var goldenName: String { "\(example)-\(screen).txt" }

    /// Every screen of the two example apps.
    static let all = [
        ExampleScreen(example: "shop", screen: "home", arguments: [:], sensitiveArguments: []),
        ExampleScreen(
            example: "shop",
            screen: "product",
            arguments: ["productID": .string("p-1")],
            sensitiveArguments: []
        ),
        ExampleScreen(example: "chat", screen: "inbox", arguments: [:], sensitiveArguments: []),
        ExampleScreen(
            example: "chat",
            screen: "conversation",
            arguments: ["conversationID": .string("c-1"), "title": .string("Family")],
            sensitiveArguments: ["title"]
        )
    ]

    /// What each screen's golden outlines it under, in order: every theme family, each as written, right to left and
    /// at the largest accessibility size.
    static let settings: [RenderTree.Settings] = Theme.Family.allCases.flatMap { family in
        [
            RenderTree.Settings(family: family),
            RenderTree.Settings(family: family, layoutDirection: "rightToLeft"),
            RenderTree.Settings(family: family, dynamicTypeSize: "accessibility5", isAccessibilitySize: true)
        ]
    }
}

/// The example apps run as a host runs them, with every source loaded from the sample content and the capabilities
/// their screens name allowed.
@MainActor
enum ExampleRun {
    /// What each source holds.
    static let data: [QualifiedName: [DataSourceState]] = [
        "shop.products": [.loaded(ShopContent.rows)],
        "shop.product": [
            .loaded(ShopContent.product(rating: .record(["average": .number(4.5), "count": .integer(12)])))
        ],
        "chat.conversations": [.loaded(ChatContent.conversations)],
        "chat.timeline": [.loaded(ChatContent.timeline, hasMore: true)]
    ]

    /// The example `name`, loaded with the examples' registrations: its lock is written for its files as they are.
    static func app(_ name: String) async throws -> ValidatedApp {
        try await load(ExampleProjects.contents(name))
    }

    /// The app `contents` hold, loaded with the examples' registrations, with a lock written for the files as they are.
    static func load(_ contents: [String: Data]) async throws -> ValidatedApp {
        var files = contents
        files[Lockfile.fileName] = nil
        files[Lockfile.fileName] = Lockfile().contents(for: files)
        return try await TestBundle.load(files, vocabulary: ExampleRegistrations.vocabulary())
    }

    /// Outlines of the example `name`, through the entry a tool uses, its sources holding `data`, on `clock`, which
    /// never moves unless the test moves it.
    static func tree(
        of name: String,
        data: [QualifiedName: [DataSourceState]] = ExampleRun.data,
        clock: ManualClock = ManualClock(startDate: ChatContent.sentDate)
    ) async throws -> RenderTree {
        let contents = try ExampleProjects.contents(name)
        let app = try await load(contents)
        let configuration = RendererConfiguration(
            adapters: try ExampleRegistrations.adapters(),
            capabilities: CapabilityPolicy(allowing: ["api.send", "message.send", "conversation.markRead"]),
            strings: try ExampleProjects.strings(contents),
            data: InMemoryDataSources(states: data),
            clock: clock,
            startDate: ChatContent.sentDate
        )
        return RenderTree(app: app, configuration: configuration)
    }
}
