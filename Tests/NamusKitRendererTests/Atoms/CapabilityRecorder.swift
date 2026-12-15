import Foundation
import NamusKitLanguage

/// Records each capability call, and lets a test hold calls open or make them fail.
///
/// A held call is a ``HeldCalls`` call: it ignores cancellation, as a capability that never returns does, so only the
/// renderer can stop waiting for it, and a test's wait for it ends when the test is cancelled.
actor CapabilityRecorder {
    /// One call: the capability and its arguments.
    struct Call: Equatable {
        let name: String
        let arguments: [Identifier: Value]
    }

    private(set) var calls: [Call] = []
    private var failures: [String: any Error] = [:]
    private var holding: Set<String> = []
    private let held = HeldCalls<Void>()
    private var result: Value = .null

    /// Makes calls of `name` throw `error`.
    func fail(_ name: String, with error: any Error = RecordedFailure()) { failures[name] = error }

    /// Holds calls of `name` open until ``release()``.
    func hold(_ name: String) { holding.insert(name) }

    /// Makes calls return `value`.
    func returns(_ value: Value) { result = value }

    /// Lets every held call finish, and holds no more.
    func release() {
        holding.removeAll()
        held.answer(())
    }

    /// Returns once `count` calls have been held open, or at once when the waiting task is cancelled.
    func waitUntilHeld(_ count: Int) async {
        await held.waitForArrivals(count)
    }

    func call(_ name: String, _ arguments: [Identifier: Value]) async throws -> Value {
        calls.append(Call(name: name, arguments: arguments))
        if holding.contains(name) {
            try? await held.call()
        }
        if let error = failures[name] { throw error }
        return result
    }

    struct RecordedFailure: Error {}
}
