import Foundation
import NamusKitLanguage
import NamusKitUI
import Synchronization
import Testing
@testable import NamusKitRenderer

// swiftlint:disable line_length

enum BuiltInFailure: Error {
    case notDrawn
}

/// A backend client a test scripts: it records each request and answers with the body given for its endpoint, or
/// holds the requests to the endpoints it's told to hold open, ignoring cancellation, as a backend that never answers
/// does.
final class ScriptedBackends: BackendClient, Sendable {
    struct Unanswered: Error {}

    private struct State {
        var requests: [BackendRequest] = []
        var waiters: [(endpoint: QualifiedName, count: Int, continuation: CheckedContinuation<Void, Never>)] = []
        var held: [CheckedContinuation<Void, Never>] = []
    }

    private let answers: [QualifiedName: Data]
    private let holding: Set<QualifiedName>
    private let state = Mutex(State())

    init(answers: [QualifiedName: Data], holding: Set<QualifiedName> = []) {
        self.answers = answers
        self.holding = holding
    }

    var requests: [BackendRequest] { state.withLock { $0.requests } }

    func send(_ request: BackendRequest) async throws -> Data {
        let ready = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.requests.append(request)
            let count = state.requests.count { $0.endpoint == request.endpoint }
            let isReady = { (waiter: (endpoint: QualifiedName, count: Int, continuation: CheckedContinuation<Void, Never>)) in
                waiter.endpoint == request.endpoint && waiter.count <= count
            }
            let ready = state.waiters.filter(isReady).map(\.continuation)
            state.waiters.removeAll(where: isReady)
            return ready
        }
        for waiter in ready { waiter.resume() }
        if holding.contains(request.endpoint) {
            // Doesn't answer until released, and ignores cancellation, so only the renderer's deadline ends the wait.
            await withCheckedContinuation { continuation in
                state.withLock { $0.held.append(continuation) }
            }
        }
        guard let answer = answers[request.endpoint] else { throw Unanswered() }
        return answer
    }

    /// Lets every held request end, unanswered.
    func release() {
        let held = state.withLock { state in
            defer { state.held.removeAll() }
            return state.held
        }
        for continuation in held { continuation.resume() }
    }

    /// Returns once `count` requests have been sent to `endpoint`.
    func waitForRequests(to endpoint: QualifiedName, count: Int) async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                guard state.requests.count(where: { $0.endpoint == endpoint }) < count else { return true }
                state.waiters.append((endpoint, count, continuation))
                return false
            }
            if ready { continuation.resume() }
        }
    }
}

/// Permissions a test scripts: the status of each now, the answer the person gives when asked for each, and whether
/// the system fails to ask.
final class ScriptedPermissions: PermissionRequester, Sendable {
    /// The system couldn't ask.
    struct CouldNotAsk: Error {}

    private let statuses: Mutex<[SystemPermission: PermissionStatus]>
    private let answers: [SystemPermission: PermissionStatus]
    private let failsToAsk: Bool
    private let askedFor = Mutex<[SystemPermission]>([])

    /// Permissions whose statuses start at `statuses`, `notDetermined` for any other, that answer a request with
    /// `answers`, or the status as it is when there's none, or that fail to ask when `failsToAsk`.
    init(
        statuses: [SystemPermission: PermissionStatus] = [:],
        answers: [SystemPermission: PermissionStatus],
        failsToAsk: Bool = false
    ) {
        self.statuses = Mutex(statuses)
        self.answers = answers
        self.failsToAsk = failsToAsk
    }

    /// The permissions the person was asked for, in order.
    var asked: [SystemPermission] { askedFor.withLock { $0 } }

    func status(of permission: SystemPermission) async -> PermissionStatus {
        statuses.withLock { $0[permission] ?? .notDetermined }
    }

    func request(_ permission: SystemPermission) async throws -> PermissionStatus {
        askedFor.withLock { $0.append(permission) }
        if failsToAsk { throw CouldNotAsk() }
        return statuses.withLock { statuses in
            let answer = answers[permission] ?? statuses[permission] ?? .notDetermined
            statuses[permission] = answer
            return answer
        }
    }
}

/// A share sheet a test scripts: it records what it was offered, and whether the person shares.
@MainActor
final class ScriptedSharing: SharePresenter {
    private let shares: Bool
    private(set) var shared: [ShareItem] = []

    init(shares: Bool) {
        self.shares = shares
    }

    func share(_ item: ShareItem) async -> Bool {
        shared.append(item)
        return shares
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
