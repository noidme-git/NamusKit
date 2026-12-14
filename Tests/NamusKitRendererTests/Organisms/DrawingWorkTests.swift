import Foundation
import NamusKitLanguage
import NamusKitRendererTesting
import Testing
@testable import NamusKitRenderer

/// The work drawing a screen takes, as the runtime counts the formulas it evaluates and `RenderTree` the nodes and
/// rows it draws: each count exact for a screen small enough to count by hand, and nothing counted while no one
/// measures.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DrawingWorkTests {
    static let project = MiniProject.home(
        extra: #"""
        "state": {
          "count": { "type": "integer", "initial": 2 },
          "tags": { "type": "list<string>", "initial": ["a", "b", "c"] }
        },
        """#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Text", "if": { "=": "screen.count > 1" }, "props": { "text": { "verbatim": "Shown" } } },
          { "type": "ForEach", "props": { "items": { "=": "screen.tags" }, "key": { "=": "item" } },
            "slots": { "content": { "type": "Text", "props": { "text": { "=": "item" } } } } }
        ] }
        """#
    )

    /// A screen whose one node shows only when a test of every element against every element, each against the whole
    /// list, holds: 60 x 60 x 60 comparisons, far more steps than one evaluation may take.
    static let runsOut = MiniProject.home(
        extra: """
        "state": {
          "big": { "type": "list<integer>", "initial": [\((0..<60).map(String.init).joined(separator: ", "))] }
        },
        """,
        body: #"""
        { "type": "Text", "if": { "=": "count(screen.big, count(screen.big, contains(screen.big, it)) > 0) > 0" },
          "props": { "text": { "verbatim": "Never" } } }
        """#
    )

    @Test func drawingCountsTheNodesRowsAndEvaluationsItTakes() async throws {
        let run = try await TestRun.start(Self.project)
        let work = await RenderTree(runtime: run.runtime).work(of: "home")
        // The VStack, the Text its `if` shows, the ForEach, and its three rows' Texts.
        #expect(work.nodes == 6)
        #expect(work.mostRows == 3)
        // `screen.count > 1` (4 steps), `screen.tags` (2), and each row's key and text, `item` (1 each).
        #expect(work.evaluations == 8)
        #expect(work.steps == 12)
        #expect(work.mostSteps == 4)
        #expect(work.exhausted == 0)
    }

    @Test func anEvaluationThatRunsOutIsCountedWithTheWholeBudget() async throws {
        let run = try await TestRun.start(Self.runsOut)
        let work = await RenderTree(runtime: run.runtime).work(of: "home")
        #expect(work.nodes == 0)
        #expect(work.evaluations == 1)
        #expect(work.exhausted == 1)
        #expect(work.mostSteps == Limits.standard.formulaSteps)
    }

    @Test func theRuntimeCountsNothingOnceTheDrawingIsMeasured() async throws {
        let run = try await TestRun.start(Self.project)
        #expect(run.runtime.evaluationCount == nil)
        _ = await RenderTree(runtime: run.runtime).work(of: "home")
        #expect(run.runtime.evaluationCount == nil)
        _ = await RenderTree(runtime: run.runtime).outline(of: "home")
        #expect(run.runtime.evaluationCount == nil)
    }

    @Test func theOutlineIsTheSameWhileItsWorkIsCounted() async throws {
        let run = try await TestRun.start(Self.project)
        let tree = RenderTree(runtime: run.runtime)
        let before = await tree.outline(of: "home")
        _ = await tree.work(of: "home")
        #expect(await tree.outline(of: "home") == before)
    }
}
