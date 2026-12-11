import Foundation
import NamusKitLanguage
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// The two example apps' screens, as outlines pinned in goldens and as drawings, in every theme family, right to left
/// and at the largest accessibility size. Images are placeholders: tests load none.
///
/// A golden that doesn't exist yet is written and the test fails once, so a new golden is always read by a person
/// before it's trusted.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct RenderTreeTests {
    /// One screen of an example, with what it's shown with.
    struct Case: CustomTestStringConvertible, Sendable {
        let example: String
        let screen: Identifier
        let arguments: [Identifier: Value]
        let sensitiveArguments: Set<Identifier>

        var testDescription: String { "\(example)/\(screen)" }
        var goldenName: String { "\(example)-\(screen).txt" }
    }

    nonisolated static let cases = [
        Case(example: "shop", screen: "home", arguments: [:], sensitiveArguments: []),
        Case(example: "shop", screen: "product", arguments: ["productID": .string("p-1")], sensitiveArguments: []),
        Case(example: "chat", screen: "inbox", arguments: [:], sensitiveArguments: []),
        Case(
            example: "chat",
            screen: "conversation",
            arguments: ["conversationID": .string("c-1"), "title": .string("Family")],
            sensitiveArguments: ["title"]
        )
    ]

    /// The variants every theme family is outlined in.
    static let variants: [RenderTree.Settings] = [
        RenderTree.Settings(),
        RenderTree.Settings(layoutDirection: "rightToLeft"),
        RenderTree.Settings(dynamicTypeSize: "accessibility5", isAccessibilitySize: true)
    ]

    static let data: [QualifiedName: [DataSourceState]] = [
        "shop.products": [.loaded(ShopContent.rows)],
        "shop.product": [.loaded(ShopContent.product(rating: .record(["average": .number(4.5), "count": .integer(12)])))],
        "chat.conversations": [.loaded(ChatContent.conversations)],
        "chat.timeline": [.loaded(ChatContent.timeline, hasMore: true)]
    ]

    /// A run of `example` with every source loaded.
    func run(_ example: String) async throws -> TestRun {
        let contents = try ExampleProjects.contents(example)
        return try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            allowing: ["api.send", "message.send", "conversation.markRead"],
            data: Self.data
        )
    }

    @Test(arguments: cases)
    func theOutlineMatchesItsGolden(_ screen: Case) async throws {
        let run = try await run(screen.example)
        let tree = RenderTree(runtime: run.runtime)
        var sections: [String] = []
        for family in Theme.Family.allCases {
            for variant in Self.variants {
                var settings = variant
                settings.family = family
                sections.append(await tree.outline(
                    of: screen.screen,
                    arguments: screen.arguments,
                    sensitiveArguments: screen.sensitiveArguments,
                    settings: settings
                ))
            }
        }
        try Golden.expect(sections.joined(separator: "\n"), named: screen.goldenName)
    }

    @Test(arguments: cases)
    func theScreenDrawsInEveryFamilyRightToLeftAndAtTheLargestSize(_ screen: Case) async throws {
        let run = try await run(screen.example)
        let instance = ScreenInstance(
            screen: screen.screen,
            arguments: screen.arguments,
            sensitiveArguments: screen.sensitiveArguments
        )
        let session = try #require(run.runtime.prepare(instance))
        await session.settled()
        for family in Theme.Family.allCases {
            for (direction, size) in [(LayoutDirection.leftToRight, DynamicTypeSize.large),
                                      (.rightToLeft, .large), (.leftToRight, .accessibility5)] {
                let view = ScreenView(session: session, runtime: run.runtime)
                    .theme(family.theme)
                    .environment(\.layoutDirection, direction)
                    .dynamicTypeSize(size)
                    .frame(width: 390, height: 844)
                let renderer = ImageRenderer(content: view)
                #expect(renderer.cgImage != nil, "\(screen.testDescription) \(family) \(direction) \(size)")
            }
        }
    }

    @Test func anOutlineNeverShowsAFallbackForTheExamples() async throws {
        for screen in Self.cases {
            let run = try await run(screen.example)
            let outline = await RenderTree(runtime: run.runtime).outline(
                of: screen.screen,
                arguments: screen.arguments,
                sensitiveArguments: screen.sensitiveArguments
            )
            #expect(!outline.contains("fallback("), "\(screen.testDescription)\n\(outline)")
        }
    }

    @Test func sensitiveContentIsMarkedPrivate() async throws {
        let run = try await run("chat")
        let outline = await RenderTree(runtime: run.runtime).outline(
            of: "conversation",
            arguments: ["conversationID": .string("c-1"), "title": .string("Family")],
            sensitiveArguments: ["title"]
        )
        let message = try #require(outline.split(separator: "\n").first { $0.contains(#"text="Hello""#) })
        #expect(message.contains("private"))
        let composer = try #require(outline.split(separator: "\n").first { $0.contains("TextField") })
        #expect(composer.contains("private"))
    }
}

/// Text pinned in a file beside the tests.
enum Golden {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Goldens")

    /// Expects `text` to match the golden `name`, writing it when there's none yet.
    static func expect(_ text: String, named name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let url = folder.appending(path: name)
        guard let golden = try? String(contentsOf: url, encoding: .utf8) else {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            Issue.record("Recorded the golden \(name); read it, then run again", sourceLocation: sourceLocation)
            return
        }
        #expect(text == golden, "The outline differs from the golden \(name)", sourceLocation: sourceLocation)
    }
}
