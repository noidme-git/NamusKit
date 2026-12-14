import Foundation
import NamusKitLanguage
import NamusKitUI
import Synchronization
@testable import NamusKitRenderer

/// Calls a test holds open, as a person who hasn't answered yet or a service that never returns: each call waits until
/// the test answers it. By default a held call ignores cancellation, as the system's own prompts and sheets do, so only
/// the renderer can stop waiting for it; one that honours cancellation ends with `CancellationError` once its task is
/// cancelled, as well-behaved work does.
///
/// A test's own waits on it end when the test is cancelled, so a suite's time limit fails a test whose call never came
/// instead of hanging it.
final class HeldCalls<Answer: Sendable>: Sendable {
    private struct State {
        var arrivals = 0
        var lastID: UInt64 = 0
        var held: [UInt64: CheckedContinuation<Answer, any Error>] = [:]
        var waiters: [UInt64: (count: Int, continuation: CheckedContinuation<Void, Never>)] = [:]

        mutating func makeID() -> UInt64 {
            lastID += 1
            return lastID
        }

        /// Takes the waiters whose count the arrivals have reached.
        mutating func takeReady() -> [CheckedContinuation<Void, Never>] {
            let ready = waiters.filter { $0.value.count <= arrivals }
            for id in ready.keys { waiters[id] = nil }
            return ready.values.map(\.continuation)
        }
    }

    private let honoursCancellation: Bool
    private let state = Mutex(State())

    /// Calls that ignore cancellation, unless `honoursCancellation`.
    init(honoursCancellation: Bool = false) {
        self.honoursCancellation = honoursCancellation
    }

    /// How many calls have come.
    var arrivals: Int { state.withLock { $0.arrivals } }

    /// Holds the call open until the test answers it, or, when calls honour cancellation, until its task is cancelled.
    func call() async throws -> Answer {
        let id = state.withLock { $0.makeID() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Answer, any Error>) in
                let (ready, isCancelled) = state.withLock { state in
                    state.arrivals += 1
                    let isCancelled = honoursCancellation && Task.isCancelled
                    if !isCancelled { state.held[id] = continuation }
                    return (state.takeReady(), isCancelled)
                }
                ready.forEach { $0.resume() }
                if isCancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            guard honoursCancellation else { return }
            state.withLock { $0.held.removeValue(forKey: id) }?.resume(throwing: CancellationError())
        }
    }

    /// Answers every call held open now with `answer`.
    func answer(_ answer: Answer) {
        let held = state.withLock { state in
            defer { state.held.removeAll() }
            return Array(state.held.values)
        }
        for continuation in held { continuation.resume(returning: answer) }
    }

    /// Returns once `count` calls have come, or at once when the waiting task is cancelled.
    func waitForArrivals(_ count: Int) async {
        let id = state.withLock { $0.makeID() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let isReady = state.withLock { state -> Bool in
                    guard state.arrivals < count, !Task.isCancelled else { return true }
                    state.waiters[id] = (count, continuation)
                    return false
                }
                if isReady { continuation.resume() }
            }
        } onCancel: {
            state.withLock { $0.waiters.removeValue(forKey: id) }?.continuation.resume()
        }
    }
}

/// A backend whose requests are held open until the test answers them, ignoring cancellation, as a backend that never
/// answers does.
final class HeldBackends: BackendClient {
    let calls = HeldCalls<Data>()

    func send(_ request: BackendRequest) async throws -> Data {
        try await calls.call()
    }
}

/// A loader whose sources report `loading` at once and stay open, and whose reloads and loads of more rows are held
/// open until the test answers them, or until they're cancelled.
final class HeldDataSources: DataSourceLoader {
    let reloads = HeldCalls<Void>(honoursCancellation: true)
    private let streams = Mutex<[AsyncStream<DataSourceState>.Continuation]>([])

    func states(of request: DataSourceRequest) -> AsyncStream<DataSourceState> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: DataSourceState.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        streams.withLock { $0.append(continuation) }
        continuation.yield(.loading)
        return stream
    }

    func reload(_ request: DataSourceRequest) async throws {
        try await reloads.call()
    }

    func loadMore(_ request: DataSourceRequest) async throws {
        try await reloads.call()
    }
}

/// Permissions whose status reads of the permissions in `heldStatuses` are held open, as a system service that never
/// answers, and whose prompts are all held open until the person, the test, answers them; every other status is
/// `notDetermined`.
final class HeldPermissions: PermissionRequester {
    let statuses = HeldCalls<PermissionStatus>()
    let prompts = HeldCalls<PermissionStatus>()
    private let heldStatuses: Set<SystemPermission>

    init(heldStatuses: Set<SystemPermission> = []) {
        self.heldStatuses = heldStatuses
    }

    func status(of permission: SystemPermission) async -> PermissionStatus {
        guard heldStatuses.contains(permission) else { return .notDetermined }
        return (try? await statuses.call()) ?? .notDetermined
    }

    func request(_ permission: SystemPermission) async throws -> PermissionStatus {
        try await prompts.call()
    }
}

/// A share sheet held open until the person, the test, closes it: true when they shared.
final class HeldSharing: SharePresenter {
    let sheets = HeldCalls<Bool>()

    func share(_ item: ShareItem) async -> Bool {
        (try? await sheets.call()) ?? false
    }
}

/// An in-app link opener whose routes are held open until the test answers whether one opened the link.
final class HeldLinks: InAppLinkOpener {
    let opens = HeldCalls<Bool>()

    func open(_ url: URL) async -> Bool {
        (try? await opens.call()) ?? false
    }
}

extension TestRun {
    /// Returns whether `task` ended, waiting until it does, or until the waiting task is cancelled, as the suite's
    /// time limit cancels it: awaiting a task's value alone would hang a test whose list never ends.
    func ended(_ task: Task<Void, Never>) async -> Bool {
        let (ends, end) = AsyncStream<Void>.makeStream()
        let watcher = Task {
            await task.value
            end.finish()
        }
        for await _ in ends {}
        watcher.cancel()
        return !Task.isCancelled
    }
}
