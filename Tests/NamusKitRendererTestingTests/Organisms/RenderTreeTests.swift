import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting
import NamusKitUI
import SwiftUI
import Testing

/// The two example apps' screens, as outlines pinned in goldens and as drawings, right to left and at the largest
/// accessibility size, the drawings in every theme family too: an outline names tokens, never colours or shapes, so
/// it's the same in each. Images are placeholders: tests load none.
///
/// The outlines come through the entry a tool uses, ``RenderTree/init(app:configuration:)``, so what a tool sees is
/// what the goldens pin. A golden that doesn't exist yet is written and the test fails once, so a new golden is always
/// read by a person before it's trusted.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct RenderTreeTests {
    @Test(arguments: ExampleScreen.all)
    func theOutlineMatchesItsGolden(_ screen: ExampleScreen) async throws {
        let tree = try await ExampleRun.tree(of: screen.example)
        var sections: [String] = []
        for settings in ExampleScreen.settings {
            sections.append(await tree.outline(
                of: screen.screen,
                arguments: screen.arguments,
                sensitiveArguments: screen.sensitiveArguments,
                settings: settings
            ))
        }
        try Golden.expect(sections.joined(separator: "\n"), named: screen.goldenName)
    }

    @Test(arguments: ExampleScreen.all)
    func theScreenDrawsInEveryFamilyRightToLeftAndAtTheLargestSize(_ screen: ExampleScreen) async throws {
        let tree = try await ExampleRun.tree(of: screen.example)
        let instance = ScreenInstance(
            screen: screen.screen,
            arguments: screen.arguments,
            sensitiveArguments: screen.sensitiveArguments
        )
        let session = try #require(tree.runtime.prepare(instance))
        await session.settled()
        for family in Theme.Family.allCases {
            for (direction, size) in [(LayoutDirection.leftToRight, DynamicTypeSize.large),
                                      (.rightToLeft, .large), (.leftToRight, .accessibility5)] {
                let view = ScreenView(session: session, runtime: tree.runtime)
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
        for screen in ExampleScreen.all {
            let outline = try await ExampleRun.tree(of: screen.example).outline(
                of: screen.screen,
                arguments: screen.arguments,
                sensitiveArguments: screen.sensitiveArguments
            )
            #expect(!outline.contains("fallback("), "\(screen.testDescription)\n\(outline)")
        }
    }

    @Test func sensitiveContentIsMarkedPrivate() async throws {
        let outline = try await ExampleRun.tree(of: "chat").outline(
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
