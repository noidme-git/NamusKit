import Foundation
import NamusKitCore
import NamusKitLanguage
import SwiftUI
import Synchronization
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// The nodes that repeat and the controls that write: a `ForEach`'s rows told apart by key, with the ones it drops
/// counted; bindings that read the state as it is now; and a `change` list that follows only a write that changed
/// the state.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RowsAndBindingsTests {
    static let project = MiniProject.home(
        extra: #"""
        "state": {
          "tags": { "type": "list<string>", "initial": ["a", "b", "a"] },
          "secrets": { "type": "list<string>", "initial": ["x"], "sensitive": true },
          "name": { "type": "string", "initial": "", "maxLength": 3 },
          "note": { "type": "string", "initial": "" },
          "changes": { "type": "integer", "initial": 0 },
          "numbers": { "type": "list<integer>", "initial": [1, 2] },
          "same": { "type": "list<string>", "initial": ["a", "a", "a"] }
        },
        """#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "ForEach", "props": { "items": { "=": "screen.tags" }, "key": { "=": "item" } },
            "slots": { "content": { "type": "Text", "props": { "text": { "=": "item" } } } } },
          { "type": "ForEach", "props": { "items": { "=": "screen.secrets" }, "key": { "=": "item" } },
            "slots": { "content": { "type": "Text", "props": { "text": { "=": "item" } } } } },
          { "type": "TextField", "props": { "text": { "bind": "screen.name" } }, "a11y": { "label": { "verbatim": "Name" } },
            "on": { "change": [ { "do": "state.set", "path": "screen.changes", "value": { "=": "screen.changes + 1" } } ] } },
          { "type": "TextField", "props": { "text": { "bind": "screen.note" }, "axis": "vertical", "lineLimit": [1, 6] },
            "a11y": { "label": { "verbatim": "Note" } } },
          { "type": "ForEach", "props": { "items": { "=": "screen.numbers" }, "key": { "=": "item / (item - item)" } },
            "slots": { "content": { "type": "Text", "props": { "text": { "verbatim": "Row" } } } } },
          { "type": "ForEach", "props": { "items": { "=": "screen.same" }, "key": { "=": "item" } },
            "slots": { "content": { "type": "Text", "props": { "text": { "=": "item" } } } } }
        ] }
        """#
    )

    func start(limits: RendererLimits = .standard) async throws -> (TestRun, ScreenSession) {
        let run = try await TestRun.start(Self.project, limits: limits)
        return (run, try await run.top())
    }

    func node(_ index: Int, _ run: TestRun, _ session: ScreenSession) throws -> ResolvedNode {
        try #require(try run.resolve(["children", String(index)], in: session)).0
    }

    // MARK: Rows

    @Test func rowsAreToldApartByKeyAndARepeatedKeyIsDropped() async throws {
        let (run, session) = try await start()
        let result = run.context(session).forEachContent(of: try node(0, run, session))
        #expect(result.rows.map(\.id) == ["s:a", "s:b"])
        #expect(result.dropped == 1)
        #expect(result.rows.map(\.locals.index) == [0, 1])
    }

    @Test func rowsPastTheLimitAreDropped() async throws {
        var limits = RendererLimits.standard
        limits.rowsPerList = 1
        let (run, session) = try await start(limits: limits)
        let result = run.context(session).forEachContent(of: try node(0, run, session))
        #expect(result.rows.map(\.id) == ["s:a"])
        #expect(result.dropped == 2)
    }

    /// A list far past the limit stops at it: the rows it may draw, and every item after them counted as dropped, with
    /// no key computed for them.
    @Test func aListFarPastTheLimitStopsAtIt() async throws {
        var limits = RendererLimits.standard
        limits.rowsPerList = 10
        let (run, session) = try await start(limits: limits)
        session.store.set(.list((0..<100_000).map { .string("t\($0)") }), at: "tags")
        let result = run.context(session).forEachContent(of: try node(0, run, session))
        #expect(result.rows.map(\.id) == (0..<10).map { "s:t\($0)" })
        #expect(result.dropped == 99_990)
    }

    @Test func aRowOfSensitiveItemsHoldsASensitiveElement() async throws {
        let (run, session) = try await start()
        let plain = run.context(session).forEachContent(of: try node(0, run, session))
        let secret = run.context(session).forEachContent(of: try node(1, run, session))
        #expect(plain.rows.allSatisfy { !$0.locals.sensitiveNames.contains("item") })
        #expect(secret.rows.allSatisfy { $0.locals.sensitiveNames.contains("item") })
    }

    @Test func anEmptyListDropsNothing() async throws {
        let (run, session) = try await start()
        session.store.set(.list([]), at: "tags")
        let result = run.context(session).forEachContent(of: try node(0, run, session))
        guard case .rows(let rows, let dropped) = result else {
            Issue.record("An empty list drew its fallback")
            return
        }
        #expect(rows.isEmpty)
        #expect(dropped == 0)
    }

    @Test func aListWhoseKeysAllHaveNoValueDrawsItsFallback() async throws {
        let (run, session) = try await start()
        let result = run.context(session).forEachContent(of: try node(4, run, session))
        guard case .fallback(let dropped) = result else {
            Issue.record("A list that dropped every row drew rows")
            return
        }
        #expect(dropped == 2)
    }

    @Test func aListOfOneRepeatedKeyDrawsItsFirstRowAndCountsTheRest() async throws {
        let (run, session) = try await start()
        let result = run.context(session).forEachContent(of: try node(5, run, session))
        guard case .rows(let rows, let dropped) = result else {
            Issue.record("A list that kept a row drew its fallback")
            return
        }
        #expect(rows.map(\.id) == ["s:a"])
        #expect(dropped == 2)
    }

    @Test func aListPastARowLimitOfNoneDrawsItsFallback() async throws {
        var limits = RendererLimits.standard
        limits.rowsPerList = 0
        let (run, session) = try await start(limits: limits)
        let result = run.context(session).forEachContent(of: try node(0, run, session))
        guard case .fallback(let dropped) = result else {
            Issue.record("A list that dropped every row drew rows")
            return
        }
        #expect(dropped == 3)
    }

    /// The decision on its own, as a literal `key` reaches it too: the validator refuses one, and the renderer, if one
    /// got through, would drop every item.
    @Test(arguments: [(0, 0, false), (0, 3, true), (2, 1, false), (2, 0, false)])
    func aListDrawsItsFallbackOnlyWhenItKeptNoneAndDroppedSome(kept: Int, dropped: Int, isFallback: Bool) {
        let rows = (0..<kept).map { ForEachRow(id: "i:\($0)", locals: LocalScope()) }
        let content = ForEachContent(keeping: rows, dropping: dropped)
        if case .fallback = content { #expect(isFallback) } else { #expect(!isFallback) }
        #expect(content.dropped == dropped)
        #expect(content.rows.count == (isFallback ? 0 : kept))
    }

    // MARK: Bindings

    @Test func aBindingReadsTheStateAsItIsNow() async throws {
        let (run, session) = try await start()
        let field = try node(2, run, session)
        let binding = try #require(field.properties.binding("text", as: String.self))
        session.store.set(.string("Al"), at: "name")
        #expect(binding.wrappedValue == "Al")
    }

    @Test func aRefusedWriteLeavesTheBindingOnTheKeptValueAndRunsNoChange() async throws {
        let (run, session) = try await start()
        let field = try node(2, run, session)
        let binding = try #require(field.properties.binding("text", as: String.self))
        let cell = try #require(session.store.boundValue(of: "name"))
        #expect(cell == .string(""))
        binding.wrappedValue = "Grace"
        #expect(binding.wrappedValue == "")
        #expect(session.runningEvents.isEmpty)
        #expect(run.entries("renderer.state").contains { $0.message == "Refused a write to screen.name: length" })
    }

    @Test func aKeptWriteRunsTheChangeList() async throws {
        let (run, session) = try await start()
        let field = try node(2, run, session)
        let binding = try #require(field.properties.binding("text", as: String.self))
        binding.wrappedValue = "Al"
        #expect(session.store.value(of: "name") == .string("Al"))
        #expect(session.runningEvents.count == 1)
        await run.until { session.store.value(of: "changes") == .integer(1) }
    }

    /// A control can set the value its state already holds, as a picker does when the person picks the option already
    /// chosen, or a stepped slider dragged within one step: the write is kept, but nothing changed, so no `change`
    /// list runs. A list starts as the write returns, so none running then means none started.
    @Test func aWriteOfTheValueTheStateHoldsRunsNoChange() async throws {
        let (run, session) = try await start()
        let field = try node(2, run, session)
        let binding = try #require(field.properties.binding("text", as: String.self))
        binding.wrappedValue = ""
        #expect(session.store.value(of: "name") == .string(""))
        #expect(session.runningEvents.isEmpty)
        #expect(session.store.value(of: "changes") == .integer(0))
    }

    @Test func aRefusedWriteRedrawsWhatReadsTheBinding() async throws {
        let (_, session) = try await start()
        let redrawn = Signal()
        withObservationTracking {
            _ = session.store.boundValue(of: "name")
        } onChange: {
            redrawn.fire()
        }
        session.store.set(.string("Grace"), at: "name")
        #expect(redrawn.hasFired)
    }

    /// Typing into one field draws again only what reads that field's state: every other node of the screen, a list
    /// of rows among them, read nothing the keystroke changed, so their views' bodies don't run again. A view's body
    /// resolves its node, so what resolving reads is what its body depends on.
    @Test func aKeystrokeInvalidatesOnlyTheNodesThatReadItsState() async throws {
        let (run, session) = try await start()
        let context = run.context(session)
        let body = try #require(session.definition).body
        var signals: [Signal] = []
        for (index, child) in body.children.enumerated() {
            let signal = Signal()
            signals.append(signal)
            withObservationTracking {
                _ = context.resolve(child, at: JSONPointer(tokens: ["body", "children", String(index)]), locals: LocalScope())
                if child.type == .forEach, case .component(let node, _) = context.resolve(child, at: JSONPointer(tokens: ["body", "children", String(index)]), locals: LocalScope()) {
                    _ = context.forEachContent(of: node)
                }
            } onChange: {
                signal.fire()
            }
        }
        let field = try node(2, run, session)
        let binding = try #require(field.properties.binding("text", as: String.self))
        binding.wrappedValue = "Al"
        #expect(signals.map(\.hasFired) == body.children.indices.map { $0 == 2 })
    }

    /// Text a formula computes for a text property holds to the content rules, as every string value does.
    @Test func textFromAFormulaThatBreaksTheContentRulesHasNoValue() async throws {
        let (run, session) = try await start()
        let row = try #require(try run.node(["children", "5"], in: session).slots["content"])
        let text = try #require(row.properties["text"])
        var locals = LocalScope()
        locals.elements["item"] = .string("A\u{202E}B")
        #expect(run.context(session).entry(text, as: .text, locals: locals) == nil)
        #expect(run.context(session).text(text, locals: locals) == nil)
        locals.elements["item"] = .string("AB")
        #expect(run.context(session).text(text, locals: locals) == "AB")
    }

    @Test func aMultilineFieldKeepsItsLineFeeds() async throws {
        let (run, session) = try await start()
        let field = try node(3, run, session)
        let binding = try #require(field.properties.binding("text", as: String.self))
        binding.wrappedValue = "First line\nSecond line"
        #expect(session.store.value(of: "note") == .string("First line\nSecond line"))
    }
}

/// Notes that an observation fired; the tracking calls it from whichever thread changed the value.
final class Signal: Sendable {
    private let fired = Mutex(false)

    func fire() { fired.withLock { $0 = true } }

    var hasFired: Bool { fired.withLock { $0 } }
}

/// A fragment's tree is drawn in a scope holding only the parameters its node passes, each sensitive when what was
/// passed is.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct FragmentTests {
    static let project = MiniProject.home(
        extra: #"""
        "state": {
          "secret": { "type": "string", "initial": "x", "sensitive": true },
          "plain": { "type": "string", "initial": "y" }
        },
        """#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Fragment", "props": { "fragment": "caption", "label": { "=": "screen.secret" } } },
          { "type": "Fragment", "props": { "fragment": "caption", "label": { "=": "screen.plain" } } }
        ] }
        """#
    ).with("fragments/caption.namus.json", #"""
    { "namus": "0.1", "kind": "fragment", "id": "caption", "params": { "label": "string" }, "body": { "type": "Text", "props": { "text": { "=": "params.label" } } } }
    """#)

    func scope(_ index: Int) async throws -> LocalScope? {
        let run = try await TestRun.start(Self.project)
        let session = try await run.top()
        let node = try run.node(["children", String(index)], in: session)
        guard case .fragment(_, let scope) = run.context(session).fragment(of: node, locals: LocalScope()) else { return nil }
        return scope
    }

    @Test func aFragmentSeesOnlyTheParametersItsNodePasses() async throws {
        let scope = try #require(try await scope(1))
        #expect(scope.fragmentParameters == ["label": .string("y")])
        #expect(scope.elements.isEmpty)
        #expect(!scope.sensitiveNames.contains("params.label"))
    }

    @Test func aParameterGivenASensitiveValueIsSensitiveInside() async throws {
        let scope = try #require(try await scope(0))
        #expect(scope.fragmentParameters == ["label": .string("x")])
        #expect(scope.sensitiveNames.contains("params.label"))
    }
}
