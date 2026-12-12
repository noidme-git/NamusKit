import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation
import Synchronization
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file it stands for.
// swiftlint:disable line_length

/// A screen's sources: asked again when the state their arguments read settles on new values, checked at the door
/// before a screen sees a value, and ended, stream and reload, when their screen goes.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SourceListenerTests {
    static let data = #"{ "namus": "0.1", "kind": "data", "id": "chat", "sources": { "conversations": { "provider": "messages.conversations" }, "timeline": { "provider": "messages.timeline", "pageSize": 50 } } }"#

    /// A home screen whose timeline follows the conversation its state names, and a next screen with the inbox.
    static let project = MiniProject.home(
        extra: #"""
        "state": { "conversation": { "type": "id", "initial": "c-1" } },
        "data": {
          "conversations": { "source": "chat.conversations" },
          "timeline": { "source": "chat.timeline", "with": { "conversationID": { "=": "screen.conversation" } } }
        },
        """#,
        body: #"{ "type": "Spacer" }"#
    )
    .with("data/chat.namus.json", data)
    .with("screens/next.namus.json", MiniProject.screen("next", extra: #""data": { "conversations": { "source": "chat.conversations" } },"#, body: #"{ "type": "Spacer" }"#))

    func start(_ loader: ScriptedDataSources, limits: RendererLimits = .standard) async throws -> (TestRun, ScreenSession) {
        let run = try await TestRun.start(Self.project, limits: limits) { $0.data = loader }
        return (run, try await run.top())
    }

    nonisolated static func message(_ id: String, text: String = "Hello") -> Value {
        .record(["id": .string(id), "text": .string(text), "isOutgoing": .bool(false), "sentDate": .date(TestRun.startDate), "status": .null, "isEdited": .bool(false)])
    }

    // MARK: Arguments

    /// The conversation changes twice in a row: once the arguments have held still for the delay, and not before, the
    /// source is asked once, for the last one, on a new stream; the old stream ends, and the new one reports.
    @Test func aSourceIsAskedAgainOnceTheStateItsArgumentsReadSettles() async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        #expect(loader.requests.map(\.name) == ["conversations", "timeline"])
        let timeline = try #require(session.listeners.first { $0.name == "timeline" })
        let sleeping = run.clock.sleeperCount

        session.store.set(.string("c-2"), at: "conversation")
        session.store.set(.string("c-3"), at: "conversation")
        await run.clock.waitForSleepers(count: sleeping + 1)
        let settling = try #require(timeline.settling)
        run.clock.advance(by: RendererLimits.standard.sourceArgumentsDelay - .milliseconds(1))
        #expect(loader.requests.count == 2)
        run.clock.advance(by: .milliseconds(1))
        await settling.value
        await loader.waitForEnd(of: 1)

        #expect(loader.requests.count == 3)
        #expect(loader.requests[2].arguments == ["conversationID": .string("c-3")])
        #expect(session.sources["timeline"]?.request == loader.requests[2])
        loader.send(.loaded(.list([Self.message("m-1")])), on: 2)
        await run.until { session.sources["timeline"]?.state.phase == .loaded }
        #expect(run.entries("renderer.data").contains { $0.level == .debug && $0.message == "Source timeline asked again: its arguments changed" })
    }

    /// Arguments that settle back where they were ask nothing, and the stream stays open.
    @Test func argumentsThatSettleUnchangedAskNothing() async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        let timeline = try #require(session.listeners.first { $0.name == "timeline" })
        let sleeping = run.clock.sleeperCount
        session.store.set(.string("c-2"), at: "conversation")
        session.store.set(.string("c-1"), at: "conversation")
        await run.clock.waitForSleepers(count: sleeping + 1)
        let settling = try #require(timeline.settling)
        run.clock.advance(by: RendererLimits.standard.sourceArgumentsDelay)
        await settling.value
        #expect(loader.requests.count == 2)
        #expect(!loader.hasEnded(1))
    }

    /// One observation per listener, however many changes have settled: after five settled changes, one write
    /// computes the arguments once and starts one wait to settle.
    @Test func oneWriteComputesTheArgumentsOnceHoweverManyChangesSettledBefore() async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        let definition = try #require(run.runtime.app.source(named: "chat.timeline"))
        let query = Query()
        let cell = SourceCell(.loading)
        let listener = SourceListener(
            name: "search",
            cell: cell,
            source: "chat.timeline",
            definition: definition,
            valueType: .list(.named("MessageRow")),
            arguments: {
                query.evaluations += 1
                return ["conversationID": .string(query.text)]
            },
            loader: loader,
            types: run.runtime.types,
            bounds: ContentBounds(Limits.standard),
            pagedListLength: nil,
            delay: .milliseconds(300),
            stopwatch: run.runtime.configuration.stopwatch,
            throttle: run.runtime.throttle,
            log: .disabled
        )
        listener.start()
        defer { listener.stop() }
        for change in 1...5 {
            let sleeping = run.clock.sleeperCount
            query.text = "q-\(change)"
            await run.clock.waitForSleepers(count: sleeping + 1)
            let settling = try #require(listener.settling)
            run.clock.advance(by: .milliseconds(300))
            await settling.value
        }
        _ = session
        let evaluated = query.evaluations
        let sleeping = run.clock.sleeperCount
        query.text = "q-6"
        await run.clock.waitForSleepers(count: sleeping + 1)
        let settling = try #require(listener.settling)
        run.clock.advance(by: .milliseconds(300))
        await settling.value
        // Once the write has settled: computed once to see the change and once to ask, never once per earlier change.
        #expect(query.evaluations == evaluated + 2)
        #expect(cell.request?.arguments == ["conversationID": .string("q-6")])
    }

    // MARK: The door

    /// A value from a loader is rebuilt from the declared type: a field nothing declares is dropped.
    @Test func aFieldNothingDeclaresIsDropped() async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        guard case .record(var fields) = Self.message("m-1") else { throw BuiltInFailure.notDrawn }
        fields["secret"] = .string("x")
        loader.send(.loaded(.list([.record(fields)])), on: 1)
        await run.until { session.sources["timeline"]?.state.phase == .loaded }
        let value = try #require(session.sources["timeline"]?.state.value)
        guard case .list(let items) = value, case .record(let kept)? = items.first else {
            Issue.record("The timeline holds \(value), not a list of records")
            return
        }
        #expect(kept["secret"] == nil)
        #expect(kept["text"] == .string("Hello"))
    }

    /// One item that breaks the content rules or the content length is dropped, and counted once at warning; the
    /// other items still show, so one message can't empty a timeline.
    @Test(arguments: [
        ScriptedDataSources.Case(value: message("m-2", text: "Hi \u{202E}there"), reason: "a bidi override"),
        ScriptedDataSources.Case(value: message("m-2", text: String(repeating: "a", count: Limits.standard.contentStringLength + 1)), reason: "text past the content length"),
        ScriptedDataSources.Case(value: .string("not a message"), reason: "a value of another type")
    ])
    func anItemThatDoesntFitIsDroppedAndTheRestShow(_ given: ScriptedDataSources.Case) async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        loader.send(.loaded(.list([Self.message("m-1"), given.value, Self.message("m-3")])), on: 1)
        await run.until { session.sources["timeline"]?.state.phase == .loaded }
        #expect(session.sources["timeline"]?.state.value == .list([Self.message("m-1"), Self.message("m-3")]), "\(given.reason)")
        let warnings = run.entries("renderer.data").filter { $0.level == .warning }.map(\.message)
        #expect(warnings == ["Source timeline dropped 1 item(s) that don't fit list<MessageRow>"])
    }

    /// Text a person pasted keeps its tabs and returns: NamusKitLanguage's content rules keep them, so no item drops.
    @Test func textWithATabAndAReturnIsKept() async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        let pasted = Value.list([Self.message("m-1", text: "a\tb"), Self.message("m-2", text: "line\r\nline")])
        loader.send(.loaded(pasted), on: 1)
        await run.until { session.sources["timeline"]?.state.phase == .loaded }
        #expect(session.sources["timeline"]?.state.value == pasted)
        #expect(!run.entries("renderer.data").contains { $0.level == .warning })
    }

    /// A value that doesn't fit as a whole, or a paged list with more items than a list draws, fails the source,
    /// keeping what it showed.
    @Test(arguments: [
        ScriptedDataSources.Case(value: .string("not a list"), reason: "a value of another type"),
        ScriptedDataSources.Case(value: .list((1...3).map { message("m-\($0)") }), reason: "a paged list past the rows a list draws")
    ])
    func aValueThatDoesntFitAsAWholeFailsTheSource(_ given: ScriptedDataSources.Case) async throws {
        var limits = RendererLimits.standard
        limits.rowsPerList = 2
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader, limits: limits)
        let shown = Value.list([Self.message("m-0")])
        loader.send(.loaded(shown), on: 1)
        await run.until { session.sources["timeline"]?.state.phase == .loaded }
        loader.send(.loaded(given.value), on: 1)
        await run.until { session.sources["timeline"]?.state.error == .failed }
        #expect(session.sources["timeline"]?.state.value == shown, "\(given.reason)")
        #expect(run.entries("renderer.data").contains { $0.level == .warning && $0.message.hasPrefix("Source timeline failed: the loader gave a value that doesn't fit") })
    }

    @Test func contentBoundsHoldAtTheBoundAndRefuseOnePast() {
        let bounds = ContentBounds(stringLength: 3, listLength: 2)
        #expect(bounds.admits(.string("abc")))
        #expect(!bounds.admits(.string("abcd")))
        #expect(bounds.admits(.string("a\u{301}b")))
        #expect(!bounds.admits(.string("a\u{301}b\u{301}")))
        #expect(bounds.admits(.list([.integer(1), .integer(2)])))
        #expect(!bounds.admits(.list([.integer(1), .integer(2), .integer(3)])))
        #expect(!bounds.admits(.record(["inner": .list([.string("abcd")])])))
        #expect(bounds.admits(.list([.integer(1), .integer(2), .integer(3)]), outerListLength: 3))
        #expect(!bounds.admits(.list([.list([.integer(1), .integer(2), .integer(3)])]), outerListLength: 3))
    }

    // MARK: Ending

    /// Leaving a screen ends its loader's stream and cancels a reload still running.
    @Test func leavingAScreenEndsItsStreamAndCancelsItsReload() async throws {
        let loader = ScriptedDataSources()
        let (run, _) = try await start(loader)
        let next = ScreenInstance(screen: "next")
        #expect(run.runtime.navigation.push(next))
        let session = try #require(run.runtime.prepare(next))
        await loader.waitForRequests(3)
        loader.holdsReloads = true
        let reload = try #require(run.runtime.runner.retry("conversations", in: session))
        await loader.waitForReloads(1)

        #expect(run.runtime.navigation.back())
        run.runtime.releaseSessions()
        await loader.waitForEnd(of: 2)
        await reload.value
        await loader.waitForCancelledReloads(1)
        #expect(session.isStopped)
    }
}

/// A search field's text, observed, and how many times the arguments read it.
@MainActor
@Observable
final class Query {
    var text = "q-0"
    @ObservationIgnored var evaluations = 0
}
