import Synchronization

/// A server that receives device tokens: it records every upload and every request to forget one, can fail the next
/// ones, and can hold either kind until a test lets them through.
final class TokenServer: Sendable {
    private struct State {
        var attempts: [String] = []
        var received: [String] = []
        var unregisterAttempts: [String] = []
        var unregistered: [String] = []
        var tokens: Set<String> = []
        var failuresToCome = 0
        var unregisterFailuresToCome = 0
    }

    private let state = Mutex(State())
    private let uploads = CallGate()
    private let unregisters = CallGate()

    /// Every token an upload was started with, in order.
    var attempts: [String] {
        state.withLock { $0.attempts }
    }

    /// The tokens that got there, in order.
    var received: [String] {
        state.withLock { $0.received }
    }

    /// Every token a request to forget was started with, in order.
    var unregisterAttempts: [String] {
        state.withLock { $0.unregisterAttempts }
    }

    /// Every token the server forgot, in order.
    var unregistered: [String] {
        state.withLock { $0.unregistered }
    }

    /// The tokens the server has now: uploaded and not forgotten.
    var tokens: Set<String> {
        state.withLock { $0.tokens }
    }

    /// Fails the next `count` requests to forget a token.
    func failNextUnregister(_ count: Int = 1) {
        state.withLock { $0.unregisterFailuresToCome = count }
    }

    /// Holds requests to forget a token until ``letUnregistersThrough()``.
    func holdUnregisters() {
        unregisters.close()
    }

    /// Lets every held request to forget a token through, and the ones after them.
    func letUnregistersThrough() {
        unregisters.open()
    }

    /// Returns once at least `count` requests to forget a token are held.
    func waitForHeldUnregisters(_ count: Int) async {
        await unregisters.waitForHeld(count)
    }

    /// Forgets a token, as a registration's unregister call does.
    func unregister(_ token: String) async throws {
        state.withLock { $0.unregisterAttempts.append(token) }
        await unregisters.pass()
        let fails = state.withLock { state in
            guard state.unregisterFailuresToCome == 0 else {
                state.unregisterFailuresToCome -= 1
                return true
            }
            state.unregistered.append(token)
            state.tokens.remove(token)
            return false
        }
        if fails {
            throw TestFailure()
        }
    }

    /// Fails the next `count` uploads.
    func failNext(_ count: Int = 1) {
        state.withLock { $0.failuresToCome = count }
    }

    /// Holds uploads until ``letUploadsThrough()``.
    func holdUploads() {
        uploads.close()
    }

    /// Lets every held upload through, and the ones after them.
    func letUploadsThrough() {
        uploads.open()
    }

    /// Returns once at least `count` uploads are held.
    func waitForHeldUploads(_ count: Int) async {
        await uploads.waitForHeld(count)
    }

    /// Receives a token, as a registration's uploader does.
    func upload(_ token: String) async throws {
        state.withLock { $0.attempts.append(token) }
        await uploads.pass()
        let fails = state.withLock { state in
            guard state.failuresToCome > 0 else {
                state.received.append(token)
                state.tokens.insert(token)
                return false
            }
            state.failuresToCome -= 1
            return true
        }
        if fails {
            throw TestFailure()
        }
    }
}

/// A gate calls pass through: open, it lets them straight through; closed, it holds them until it opens. A held call
/// ignores cancellation, as a request already sent to a server does.
private final class CallGate: Sendable {
    private struct Watcher {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var isClosed = false
        var held: [CheckedContinuation<Void, Never>] = []
        var watchers: [Watcher] = []
    }

    private let state = Mutex(State())

    /// Holds the calls from now on.
    func close() {
        state.withLock { $0.isClosed = true }
    }

    /// Lets every held call through, and the ones after them.
    func open() {
        let held = state.withLock { state in
            state.isClosed = false
            defer { state.held = [] }
            return state.held
        }
        for call in held {
            call.resume()
        }
    }

    /// Returns once at least `count` calls are held.
    func waitForHeld(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isReady = state.withLock { state in
                guard state.held.count < count else { return true }
                state.watchers.append(Watcher(count: count, continuation: continuation))
                return false
            }
            if isReady {
                continuation.resume()
            }
        }
    }

    /// Returns at once while the gate is open, and once it opens while it's closed.
    func pass() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let (passes, ready) = state.withLock { state -> (Bool, [Watcher]) in
                guard state.isClosed else { return (true, []) }
                state.held.append(continuation)
                let held = state.held.count
                let ready = state.watchers.filter { $0.count <= held }
                state.watchers.removeAll { $0.count <= held }
                return (false, ready)
            }
            for watcher in ready {
                watcher.continuation.resume()
            }
            if passes {
                continuation.resume()
            }
        }
    }
}
