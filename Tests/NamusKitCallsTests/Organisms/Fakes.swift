import Foundation
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitCalls

/// The date the test clock's start stands for.
let testStartDate = Date(timeIntervalSince1970: 1_800_000_000)

/// A call system that records what it's told, and performs actions as a test says.
@MainActor
final class FakeCallSystem: CallSystem {
    enum Record: Equatable {
        case reportedIncoming(UUID)
        case reportedDiscarded
        case reportedConnecting(UUID)
        case reportedConnected(UUID, Date)
        case reportedEnded(UUID, CallEndReason)
        case reportedUpdated(Call)
        case requestedStart(UUID)
        case requestedAnswer(UUID)
        case requestedEnd(UUID)
        case requestedHold(UUID, Bool)
        case requestedMute(UUID, Bool)
        /// The system finished reporting a call, which a test held back: the call's identifier, nil for a discarded
        /// one.
        case reportCompleted(UUID?)
    }

    var actionHandler: (@MainActor (CallSystemAction) -> Bool)?
    private(set) var records: [Record] = []

    /// What reporting an incoming call answers.
    var incomingResult: Result<Void, CallError> = .success(())
    /// What requesting a start throws, if anything.
    var startError: CallError?
    /// Whether report completions wait for ``finishReports()``, as the system's come later.
    var holdsReportCompletions = false
    /// Whether request completions wait for ``finishRequests()``, as CallKit's transactions finish later.
    var holdsRequestCompletions = false
    private var heldCompletions: [(id: UUID?, completion: @MainActor () -> Void)] = []
    private var heldRequestCompletions: [@MainActor () -> Void] = []

    func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void) {
        records.append(.reportedIncoming(call.id))
        let result = incomingResult
        complete(call.id) { completion(result) }
    }

    func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        records.append(.reportedDiscarded)
        complete(nil, completion)
    }

    func reportConnecting(_ id: UUID) {
        records.append(.reportedConnecting(id))
    }

    func reportConnected(_ id: UUID, at date: Date) {
        records.append(.reportedConnected(id, date))
    }

    func reportEnded(_ id: UUID, reason: CallEndReason, at date: Date) {
        records.append(.reportedEnded(id, reason))
    }

    func reportUpdated(_ call: Call) {
        records.append(.reportedUpdated(call))
    }

    func request(
        _ request: CallSystemRequest,
        completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void
    ) {
        var result: Result<Void, CallError> = .success(())
        switch request {
        case .start(let call):
            records.append(.requestedStart(call.id))
            if let startError {
                result = .failure(startError)
            }
        case .answer(let id): records.append(.requestedAnswer(id))
        case .end(let id): records.append(.requestedEnd(id))
        case .setHeld(let id, let isOnHold): records.append(.requestedHold(id, isOnHold))
        case .setMuted(let id, let isMuted): records.append(.requestedMute(id, isMuted))
        }
        if holdsRequestCompletions {
            heldRequestCompletions.append { completion(result) }
        } else {
            completion(result)
        }
    }

    /// Performs an action as the system's screen would.
    func perform(_ action: CallSystemAction) -> Bool {
        actionHandler?(action) ?? false
    }

    /// Calls the report completions held back, in order, recording each.
    func finishReports() {
        let completions = heldCompletions
        heldCompletions = []
        for held in completions {
            records.append(.reportCompleted(held.id))
            held.completion()
        }
    }

    /// Calls the request completions held back, in order.
    func finishRequests() {
        let completions = heldRequestCompletions
        heldRequestCompletions = []
        completions.forEach { $0() }
    }

    private func complete(_ id: UUID?, _ completion: @escaping @MainActor () -> Void) {
        if holdsReportCompletions {
            heldCompletions.append((id, completion))
        } else {
            completion()
        }
    }
}

/// A media engine that records what it's asked, in order.
final class FakeMediaEngine: CallMediaEngine {
    enum Command: Equatable {
        case prepare(UUID)
        case start(UUID, isMuted: Bool)
        case stop(UUID, CallState)
        case setMuted(UUID, Bool)
        case setHeld(UUID, Bool)
        case startAudio
        case stopAudio
    }

    struct StartFailure: Error {}

    private struct State {
        var commands: [Command] = []
        var failsStart = false
        var holdsPrepares = false
        var heldPrepares: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var commands: [Command] {
        state.withLock { $0.commands }
    }

    /// Whether ``prepare(_:)`` waits for ``finishPrepares()`` before it's done, as media that gathers takes a while.
    var holdsPrepares: Bool {
        get { state.withLock { $0.holdsPrepares } }
        set { state.withLock { $0.holdsPrepares = newValue } }
    }

    /// Whether a prepare waits for ``finishPrepares()``.
    var isPreparing: Bool {
        state.withLock { !$0.heldPrepares.isEmpty }
    }

    /// Lets the prepares that wait finish.
    func finishPrepares() {
        let held = state.withLock { state in
            defer { state.heldPrepares = [] }
            return state.heldPrepares
        }
        held.forEach { $0.resume() }
    }

    /// Whether ``start(_:)`` throws.
    var failsStart: Bool {
        get { state.withLock { $0.failsStart } }
        set { state.withLock { $0.failsStart = newValue } }
    }

    func prepare(_ call: Call) async {
        if holdsPrepares {
            await withCheckedContinuation { continuation in
                state.withLock { $0.heldPrepares.append(continuation) }
            }
        }
        record(.prepare(call.id))
    }

    func start(_ call: Call) async throws {
        let fails = state.withLock { state in
            state.commands.append(.start(call.id, isMuted: call.isMuted))
            return state.failsStart
        }
        if fails {
            throw StartFailure()
        }
    }

    func stop(_ call: Call) async {
        record(.stop(call.id, call.state))
    }

    func setMuted(_ isMuted: Bool, for call: Call) async {
        record(.setMuted(call.id, isMuted))
    }

    func setHeld(_ isOnHold: Bool, for call: Call) async {
        record(.setHeld(call.id, isOnHold))
    }

    func startAudio() async {
        record(.startAudio)
    }

    func stopAudio() async {
        record(.stopAudio)
    }

    private func record(_ command: Command) {
        state.withLock { $0.commands.append(command) }
    }
}

/// A center with a fake system and media engine, on a test clock.
@MainActor
final class Harness {
    let clock = ManualClock(startDate: testStartDate)
    let system = FakeCallSystem()
    let media = FakeMediaEngine()
    let center: CallCenter

    init(policy: CallCenter.Policy = .standard) {
        let clock = clock
        center = CallCenter(system: system, media: media, policy: policy, clock: clock, now: { clock.date })
    }

    /// The date `offset` after the clock's start.
    func date(after offset: Duration) -> Date {
        testStartDate.addingTimeInterval(Double(offset.components.seconds))
    }

    /// A call that came in from `name`.
    static func incoming(_ name: String = "caller", hasVideo: Bool = false) -> IncomingCall {
        IncomingCall(id: UUID(), handle: CallHandle(name), displayName: name, hasVideo: hasVideo)
    }

    /// Starts a call and waits until the system and media have it.
    func startCall(to name: String = "callee") async throws -> Call {
        let call = try await center.startCall(to: CallHandle(name), displayName: name)
        await center.waitUntilIdle()
        return call
    }

    /// Rings a call that came in and waits until the system has it.
    func ring(_ incoming: IncomingCall = Harness.incoming()) async throws -> Call {
        let call = try await center.reportIncomingCall(incoming)
        await center.waitUntilIdle()
        return call
    }

    /// A call this device made, answered and connected.
    func connectedOutgoingCall(to name: String = "callee") async throws -> Call {
        let call = try await startCall(to: name)
        center.reportAnswered(call.id)
        center.reportConnected(call.id)
        await center.waitUntilIdle()
        return try #require(center.call(call.id))
    }

    /// A call that came in, answered here and connected.
    func connectedIncomingCall(_ incoming: IncomingCall = Harness.incoming()) async throws -> Call {
        let call = try await ring(incoming)
        try center.answer(call.id)
        center.reportConnected(call.id)
        await center.waitUntilIdle()
        return try #require(center.call(call.id))
    }

    /// Moves the clock by `duration`, then waits until what the center asked of the system and the media is done: the
    /// settle window a check that nothing happened waits out.
    func advance(by duration: Duration) async {
        clock.advance(by: duration)
        await center.waitUntilIdle()
    }

    /// Moves the clock by `duration`, then waits for the first update to the call `id` that ends it.
    func advance(by duration: Duration, untilEnded id: UUID) async -> Call? {
        let updates = center.updates()
        clock.advance(by: duration)
        let ended = await firstUpdate(in: updates) { $0.id == id && !$0.state.isLive }
        await center.waitUntilIdle()
        return ended
    }

    /// The state of the call `id`, live or not, as the last update had it.
    func state(of id: UUID) -> CallState? {
        center.call(id)?.state
    }
}

/// A source that hands a test's tokens and pushes to the receiver.
@MainActor
final class FakeVoIPPushSource: VoIPPushSource {
    private(set) var receiver: VoIPPushReceiver?
    private(set) var isStarted = false

    func start(_ receiver: VoIPPushReceiver) {
        self.receiver = receiver
        isStarted = true
    }

    func stop() {
        isStarted = false
    }
}

/// A server that records the tokens uploaded to it, and fails when told to.
final class FakeTokenServer: Sendable {
    struct UploadFailure: Error {}

    private struct State {
        var uploads: [String] = []
        var failures = 0
    }

    private let state = Mutex(State())

    /// The tokens uploaded, as lowercase hex, in order.
    var uploads: [String] {
        state.withLock { $0.uploads }
    }

    /// Makes the next `count` uploads fail.
    func fail(next count: Int) {
        state.withLock { $0.failures = count }
    }

    func upload(_ token: String) throws {
        try state.withLock { state in
            if state.failures > 0 {
                state.failures -= 1
                throw UploadFailure()
            }
            state.uploads.append(token)
        }
    }
}

/// The first `count` updates a stream gives.
func collect(_ count: Int, from updates: AsyncStream<Call>) async -> [Call] {
    var calls: [Call] = []
    for await call in updates {
        calls.append(call)
        if calls.count == count {
            break
        }
    }
    return calls
}

/// The first update a stream gives that `isWanted` takes.
@MainActor
func firstUpdate(in updates: AsyncStream<Call>, where isWanted: (Call) -> Bool) async -> Call? {
    for await call in updates where isWanted(call) {
        return call
    }
    return nil
}

/// How many turns ``eventually(_:)`` gives other tasks, and ``settle()`` waits.
let settleTurns = 10_000

/// Lets other tasks run until `condition` holds, without sleeping: true once it holds, false if it never does within
/// ``settleTurns`` turns.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<settleTurns {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Lets other tasks run for a while, for a test that checks something doesn't happen: as many turns as
/// ``eventually(_:)`` allows a change that does happen.
@MainActor
func settle() async {
    for _ in 0..<settleTurns {
        await Task.yield()
    }
}
