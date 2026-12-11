import Foundation
import NamusKitCore
import NamusKitLanguage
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

    // MARK: The door

    /// A value from a loader is rebuilt from the declared type: a field nothing declares is dropped.
    @Test func aFieldNothingDeclaresIsDropped() async throws {
        let loader = ScriptedDataSources()
        let (run, session) = try await start(loader)
        guard case .record(var fields) = Self.message("m-1") else { return }
        fields["secret"] = .string("x")
        loader.send(.loaded(.list([.record(fields)])), on: 1)
        await run.until { session.sources["timeline"]?.state.phase == .loaded }
        guard case .list(let items)? = session.sources["timeline"]?.state.value, case .record(let kept)? = items.first else {
            Issue.record("The timeline didn't load")
            return
        }
        #expect(kept["secret"] == nil)
        #expect(kept["text"] == .string("Hello"))
    }

    /// Text that breaks the content rules, text past the content length and a paged list past the rows a list draws
    /// each fail the source, keeping what it showed.
    @Test(arguments: [
        ScriptedDataSources.Case(value: .list([message("m-1", text: "Hi \u{202E}there")]), reason: "a bidi override"),
        ScriptedDataSources.Case(value: .list([message("m-1", text: String(repeating: "a", count: Limits.standard.contentStringLength + 1))]), reason: "text past the content length"),
        ScriptedDataSources.Case(value: .list((1...3).map { message("m-\($0)") }), reason: "a paged list past the rows a list draws")
    ])
    func aValueThatDoesntFitFailsTheSource(_ given: ScriptedDataSources.Case) async throws {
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

/// A loader a test scripts: it records every request, sends each stream what the test sends it, records each stream
/// that ended, and can hold reloads open until they're cancelled.
final class ScriptedDataSources: DataSourceLoader, Sendable {
    /// A value a test hands the source, and why it doesn't fit.
    struct Case: Sendable, CustomTestStringConvertible {
        let value: Value
        let reason: String
        var testDescription: String { reason }
    }

    private struct State {
        var requests: [DataSourceRequest] = []
        var streams: [AsyncStream<DataSourceState>.Continuation] = []
        var ended: Set<Int> = []
        var reloads = 0
        var cancelledReloads = 0
        var holdsReloads = false
        var heldReloads: [Int: CheckedContinuation<Void, Never>] = [:]
        var waiters: [(condition: @Sendable (State) -> Bool, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    /// The requests, in the order they came.
    var requests: [DataSourceRequest] { state.withLock { $0.requests } }

    /// Whether reloads wait until they're cancelled.
    var holdsReloads: Bool {
        get { state.withLock { $0.holdsReloads } }
        set { state.withLock { $0.holdsReloads = newValue } }
    }

    /// Whether the stream of the `index`th request ended.
    func hasEnded(_ index: Int) -> Bool { state.withLock { $0.ended.contains(index) } }

    func states(of request: DataSourceRequest) -> AsyncStream<DataSourceState> {
        let (stream, continuation) = AsyncStream.makeStream(of: DataSourceState.self, bufferingPolicy: .bufferingNewest(1))
        let index = change {
            $0.requests.append(request)
            $0.streams.append(continuation)
            return $0.requests.count - 1
        }
        continuation.onTermination = { [weak self] _ in self?.change { $0.ended.insert(index) } }
        continuation.yield(.loading)
        return stream
    }

    /// Sends `state` on the stream of the `index`th request.
    func send(_ state: DataSourceState, on index: Int) {
        let continuation = self.state.withLock { $0.streams[index] }
        continuation.yield(state)
    }

    func reload(_ request: DataSourceRequest) async throws {
        let (number, holds) = change { state -> (Int, Bool) in
            state.reloads += 1
            return (state.reloads, state.holdsReloads)
        }
        guard holds else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let cancelled = change { state -> Bool in
                    guard state.cancelledReloads < number else { return true }
                    state.heldReloads[number] = continuation
                    return false
                }
                if cancelled { continuation.resume() }
            }
        } onCancel: {
            let held = change { state -> CheckedContinuation<Void, Never>? in
                state.cancelledReloads += 1
                return state.heldReloads.removeValue(forKey: number)
            }
            held?.resume()
        }
        throw CancellationError()
    }

    func loadMore(_ request: DataSourceRequest) async throws {
        try await reload(request)
    }

    // MARK: Waiting

    func waitForRequests(_ count: Int) async { await wait { $0.requests.count >= count } }
    func waitForEnd(of index: Int) async { await wait { $0.ended.contains(index) } }
    func waitForReloads(_ count: Int) async { await wait { $0.reloads >= count } }
    func waitForCancelledReloads(_ count: Int) async { await wait { $0.cancelledReloads >= count } }

    private func wait(until condition: @escaping @Sendable (State) -> Bool) async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                guard !condition(state) else { return true }
                state.waiters.append((condition, continuation))
                return false
            }
            if ready { continuation.resume() }
        }
    }

    /// Changes the state, and wakes the waiters whose condition now holds.
    @discardableResult
    private func change<Output>(_ body: (inout State) -> Output) -> Output {
        let (result, ready) = state.withLock { state -> (Output, [CheckedContinuation<Void, Never>]) in
            let result = body(&state)
            let snapshot = state
            var ready: [CheckedContinuation<Void, Never>] = []
            state.waiters.removeAll { waiter in
                guard waiter.condition(snapshot) else { return false }
                ready.append(waiter.continuation)
                return true
            }
            return (result, ready)
        }
        for continuation in ready { continuation.resume() }
        return result
    }
}
