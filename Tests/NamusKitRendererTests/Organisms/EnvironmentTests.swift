import Foundation
import NamusKitLanguage
import NamusKitRendererTesting
import SwiftUI
import Testing
@testable import NamusKitRenderer

/// What formulas read under `env` comes from SwiftUI's own values through the one mapping a host follows: an outline's
/// settings reach every formula that reads them, whether text is at an accessibility size follows from its size, and
/// the outline's first line names what formulas read and the theme the app wears.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct EnvironmentTests {
    /// One outline's settings, the first line it's drawn with, and the words of the Texts it draws.
    struct Case: Sendable, CustomTestStringConvertible {
        let settings: RenderTree.Settings
        let header: String
        let reads: [String]
        var testDescription: String { header }
    }

    /// A screen with a Text for each value it reads of the environment: the direction, the scheme and whether text is
    /// at an accessibility size as Texts shown only when right to left, dark or at such a size, and the text size and
    /// the locale as the words they are.
    static let project = MiniProject.home(body: #"""
        { "type": "VStack", "children": [
          { "type": "Text", "if": { "=": "env.layoutDirection == 'rightToLeft'" },
            "props": { "text": { "verbatim": "rightToLeft" } } },
          { "type": "Text", "if": { "=": "env.colorScheme == 'dark'" }, "props": { "text": { "verbatim": "dark" } } },
          { "type": "Text", "props": { "text": { "=": "env.dynamicTypeSize" } } },
          { "type": "Text", "if": { "=": "env.isAccessibilitySize" },
            "props": { "text": { "verbatim": "accessible" } } },
          { "type": "Text", "props": { "text": { "=": "env.locale" } } }
        ] }
        """#)

    nonisolated static let cases = [
        Case(
            settings: RenderTree.Settings(),
            header: "theme=brand direction=leftToRight scheme=light type=large locale=en",
            reads: ["large", "en"]
        ),
        Case(
            settings: RenderTree.Settings(layoutDirection: .rightToLeft, colorScheme: .dark),
            header: "theme=brand direction=rightToLeft scheme=dark type=large locale=en",
            reads: ["rightToLeft", "dark", "large", "en"]
        ),
        // The largest size short of the accessibility sizes, and the smallest of them.
        Case(
            settings: RenderTree.Settings(dynamicTypeSize: .xxxLarge),
            header: "theme=brand direction=leftToRight scheme=light type=xxxLarge locale=en",
            reads: ["xxxLarge", "en"]
        ),
        Case(
            settings: RenderTree.Settings(dynamicTypeSize: .accessibility1),
            header: "theme=brand direction=leftToRight scheme=light type=accessibility1 locale=en",
            reads: ["accessibility1", "accessible", "en"]
        ),
        Case(
            settings: RenderTree.Settings(locale: Locale(identifier: "hi_IN")),
            header: "theme=brand direction=leftToRight scheme=light type=large locale=hi_IN",
            reads: ["large", "hi_IN"]
        )
    ]

    @Test(arguments: cases)
    func anOutlineIsDrawnUnderItsSettingsAsFormulasReadThem(_ example: Case) async throws {
        let run = try await TestRun.start(Self.project)
        let outline = await RenderTree(runtime: run.runtime).outline(of: "home", settings: example.settings)
        let lines = outline.split(separator: "\n").map(String.init)
        #expect(lines.first == example.header)
        let words = lines.compactMap { line in
            line.firstRange(of: "Text text=").map { String(line[$0.upperBound...]) }
        }
        #expect(words == example.reads.map { "\"\($0)\"" }, "\(outline)")
    }

    @Test func eachOutlineTakesOnItsOwnSettings() async throws {
        let run = try await TestRun.start(Self.project)
        let tree = RenderTree(runtime: run.runtime)
        let first = await tree.outline(of: "home")
        let largest = await tree.outline(of: "home", settings: RenderTree.Settings(dynamicTypeSize: .accessibility5))
        #expect(largest.contains(#"text="accessible""#))
        #expect(await tree.outline(of: "home") == first)
    }
}
