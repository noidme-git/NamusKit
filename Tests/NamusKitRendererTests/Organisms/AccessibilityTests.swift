import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRendererTesting
import SwiftUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// What VoiceOver reads and offers reaches every component the same way: labels, hints and values resolved from
/// words and formulas, headers, grouping, order and named actions, which run as a person's own.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AccessibilityTests {
    static let project = MiniProject.home(
        manifest: #""capabilities": ["message.send"]"#,
        extra: #""state": { "count": { "type": "integer", "initial": 3 } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Icon", "props": { "systemImage": "star", "name": { "string": "a11y.star" } },
            "a11y": {
              "label": { "string": "a11y.label" },
              "hint": { "verbatim": "Opens the details" },
              "value": { "string": "a11y.count", "args": [ { "=": "screen.count" } ] },
              "isHeader": true, "combine": true, "sortPriority": 2,
              "actions": [ { "name": { "string": "a11y.send" },
                "do": [ { "do": "message.send", "with": { "conversationID": "c-1", "text": "Hi" } } ] } ]
            } },
          { "type": "app.Tile", "props": { "title": { "verbatim": "Tile" } }, "a11y": { "label": { "verbatim": "A tile" } } },
          { "type": "Text", "props": { "text": { "verbatim": "Hidden" } }, "a11y": { "hidden": true } },
          { "type": "Text", "props": { "text": { "verbatim": "Title" } }, "a11y": { "isHeader": true } },
          { "type": "VStack", "a11y": { "label": { "verbatim": "Totals" } }, "children": [ { "type": "Spacer" } ] },
          { "type": "VStack", "children": [ { "type": "Spacer" } ] },
          { "type": "Button", "props": { "title": { "verbatim": "Pay" } }, "a11y": { "label": { "verbatim": "Pay now" } } }
        ] }
        """#
    ).adding(words: [
        "a11y.star": "Star", "a11y.label": "Favourites", "a11y.count": "%lld items", "a11y.send": "Send hello"
    ])

    func start(allowing allowed: Set<QualifiedName> = ["message.send"]) async throws -> (TestRun, ScreenSession) {
        let run = try await TestRun.start(Self.project, allowing: allowed)
        return (run, try await run.top())
    }

    @Test func labelsHintsAndValuesAreResolvedFromWordsAndFormulas() async throws {
        let (run, session) = try await start()
        let modifiers = try #require(try run.resolve(["children", "0"], in: session)).1
        #expect(modifiers.label == "Favourites")
        #expect(modifiers.hint == "Opens the details")
        #expect(modifiers.value == "3 items")
        #expect(modifiers.isHeader)
        #expect(modifiers.combinesChildren)
        #expect(modifiers.sortPriority == 2)
        #expect(modifiers.actionNames == ["Send hello"])
    }

    @Test func aValueFollowsTheStateItReads() async throws {
        let (run, session) = try await start()
        session.store.set(.integer(5), at: "count")
        #expect(try run.resolve(["children", "0"], in: session)?.1.value == "5 items")
    }

    @Test func hiddenIsPassedThrough() async throws {
        let (run, session) = try await start()
        #expect(try run.resolve(["children", "2"], in: session)?.1.isHidden == true)
    }

    @Test func aNamedActionRunsAsThePersonsOwnAction() async throws {
        let (run, session) = try await start()
        let icon = try #require(try run.resolve(["children", "0"], in: session)).0
        let task = try #require(icon.performAccessibilityAction(at: 0))
        #expect(await run.ended(task))
        #expect(await run.recorder.calls.map(\.name) == ["message.send"])
    }

    @Test func anActionOutOfRangeStartsNothing() async throws {
        let (run, session) = try await start()
        let icon = try #require(try run.resolve(["children", "0"], in: session)).0
        #expect(icon.performAccessibilityAction(at: 3) == nil)
        #expect(session.runningEvents.isEmpty)
        #expect(await run.recorder.calls.isEmpty)
    }

    @Test func aNodeMakesAnElementOnlyWhenItCombinesOrIsALabelledGroup() async throws {
        let (run, session) = try await start()
        func element(_ index: Int) throws -> AccessibilityElement? {
            try run.resolve(["children", String(index)], in: session)?.1.element
        }
        #expect(try element(0) == .combined)
        #expect(try element(1) == .own)
        #expect(try element(3) == .own)
        #expect(try element(4) == .contained)
        #expect(try element(5) == .own)
        #expect(try element(6) == .own)
        let header = try #require(try run.resolve(["children", "3"], in: session)).1
        #expect(header.isHeader)
        let button = try #require(try run.resolve(["children", "6"], in: session)).1
        #expect(button.label == "Pay now")
    }

    @Test func anAddedComponentGetsTheSameAccessibilityAroundIt() async throws {
        let (run, session) = try await start()
        let (tile, modifiers) = try #require(try run.resolve(["children", "1"], in: session))
        #expect(tile.properties.text("title") == "Tile")
        #expect(modifiers.label == "A tile")
        let outline = RenderTree.describe(tile, modifiers)
        #expect(outline == #"app.Tile title="Tile" a11y.label="A tile""#)
    }
}
