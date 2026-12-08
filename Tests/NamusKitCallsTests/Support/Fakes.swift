import Foundation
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
    }

    var actionHandler: (@MainActor (CallSystemAction) -> Bool)?
    private(set) var records: [Record] = []

    /// What reporting an incoming call answers.
    var incomingResult: Result<Void, CallError> = .success(())
    /// What requesting a start throws, if anything.
    var startError: CallError?
    /// Whether report completions wait for ``finishReports()``, as the system's come later.
    var holdsReportCompletions = false
    private var heldCompletions: [@MainActor () -> Void] = []

    func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void) {
        records.append(.reportedIncoming(call.id))
        let result = incomingResult
        complete { completion(result) }
    }

    func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        records.append(.reportedDiscarded)
        complete(completion)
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

    func requestStart(_ call: Call) async throws(CallError) {
        records.append(.requestedStart(call.id))
        if let startError {
            throw startError
        }
    }

    func requestAnswer(_ id: UUID) async throws(CallError) {
        records.append(.requestedAnswer(id))
    }

    func requestEnd(_ id: UUID) async throws(CallError) {
        records.append(.requestedEnd(id))
    }

    func requestHold(_ isOnHold: Bool, for id: UUID) async throws(CallError) {
        records.append(.requestedHold(id, isOnHold))
    }

    func requestMute(_ isMuted: Bool, for id: UUID) async throws(CallError) {
        records.append(.requestedMute(id, isMuted))
    }

    /// Performs an action as the system's screen would.
    func perform(_ action: CallSystemAction) -> Bool {
        actionHandler?(action) ?? false
    }

    /// Calls the report completions held back, in order.
    func finishReports() {
        let completions = heldCompletions
        heldCompletions = []
        completions.forEach { $0() }
    }

    private func complete(_ completion: @escaping @MainActor () -> Void) {
        if holdsReportCompletions {
            heldCompletions.append(completion)
        } else {
            completion()
        }
    }
}

/// A media engine that records what it's asked, in order.
final class FakeMediaEngine: CallMediaEngine {
    enum Command: Equatable {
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
    }

    private let state = Mutex(State())

    var commands: [Command] {
        state.withLock { $0.commands }
    }

    /// Whether ``start(_:)`` throws.
    var failsStart: Bool {
        get { state.withLock { $0.failsStart } }
        set { state.withLock { $0.failsStart = newValue } }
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
    let clock = TestClock()
    let system = FakeCallSystem()
    let media = FakeMediaEngine()
    let center: CallCenter

    init(policy: CallCenter.Policy = .standard) {
        let clock = clock
        center = CallCenter(
            system: system,
            media: media,
            policy: policy,
            clock: clock,
            now: {
                let offset = clock.now.offset.components
                return testStartDate.addingTimeInterval(Double(offset.seconds) + Double(offset.attoseconds) / 1e18)
            }
        )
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

/// A registry that hands a test's tokens and pushes to the receiver.
@MainActor
final class FakeVoIPPushRegistry: VoIPPushRegistry {
    private(set) var receiver: VoIPPushReceiver?
    private(set) var isRegistered = false

    func register(_ receiver: VoIPPushReceiver) {
        self.receiver = receiver
        isRegistered = true
    }

    func unregister() {
        isRegistered = false
    }
}

/// An uploader that records what it sends, and fails when told to.
actor FakeTokenUploader: PushTokenUploader {
    enum Upload: Equatable {
        case token(Data)
        case removal
    }

    struct UploadFailure: Error {}

    private(set) var uploads: [Upload] = []
    private var failures = 0

    /// Makes the next `count` uploads fail.
    func fail(next count: Int) {
        failures = count
    }

    func upload(_ token: Data) async throws {
        try check()
        uploads.append(.token(token))
    }

    func removeToken() async throws {
        try check()
        uploads.append(.removal)
    }

    private func check() throws {
        if failures > 0 {
            failures -= 1
            throw UploadFailure()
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
