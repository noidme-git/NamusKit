import Foundation
import NamusKitCore
import Observation
import Synchronization
import Testing
@testable import NamusKitApp

/// What the test modules and handlers did, in the order they did it.
final class Journal: Sendable {
    private let lines = Mutex<[String]>([])

    func record(_ line: String) {
        lines.withLock { $0.append(line) }
    }

    var entries: [String] {
        lines.withLock { $0 }
    }

    /// The entries that start with `prefix`, such as "start".
    func entries(startingWith prefix: String) -> [String] {
        entries.filter { $0.hasPrefix(prefix + " ") }
    }
}

/// A wait a test ends by opening the gate: no clock, no sleep.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var lastID: UInt64 = 0
        var waiters: [UInt64: CheckedContinuation<Void, any Error>] = [:]
    }

    private let state = Mutex(State())

    /// Waits until the gate opens; throws `CancellationError` when the waiting task is cancelled.
    func wait() async throws {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let now: Result<Void, any Error>? = state.withLock { state in
                    if state.isOpen {
                        return .success(())
                    }
                    if Task.isCancelled {
                        return .failure(CancellationError())
                    }
                    state.waiters[id] = continuation
                    return nil
                }
                if let now {
                    continuation.resume(with: now)
                }
            }
        } onCancel: {
            let waiter = state.withLock { $0.waiters.removeValue(forKey: id) }
            waiter?.resume(throwing: CancellationError())
        }
    }

    /// Waits until the gate opens, whether or not the waiting task is cancelled: a module that ignores cancellation.
    func waitIgnoringCancellation() async {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let isOpen = state.withLock { state in
                if state.isOpen {
                    return true
                }
                state.waiters[id] = continuation
                return false
            }
            if isOpen {
                continuation.resume()
            }
        }
    }

    /// Opens the gate, ending every wait.
    func open() {
        let waiters = state.withLock { state in
            state.isOpen = true
            defer { state.waiters = [:] }
            return Array(state.waiters.values)
        }
        waiters.forEach { $0.resume() }
    }
}

/// A value a module's start can leave for the test to read.
final class Box<Value: Sendable>: Sendable {
    private let value: Mutex<Value?>

    init(_ value: Value? = nil) {
        self.value = Mutex(value)
    }

    func set(_ newValue: Value) {
        value.withLock { $0 = newValue }
    }

    var current: Value? {
        value.withLock { $0 }
    }
}

/// An entry each test module registers, named after it.
struct Note: Identifiable, Sendable {
    let id: String
}

/// An error a test module throws.
enum TestFailure: Error {
    case refused
}

/// A module whose start, stop and scene changes do what a test says, and write to a journal.
struct TestModule: Module {
    let id: ModuleID
    var dependencies: [ModuleDependency] = []
    var capabilities: [AnyCapability] = []
    var routes: [RouteHandler] = []
    let journal: Journal
    /// What the start does, after it's written "start <id>".
    var body: @Sendable (any ModuleContext) async throws -> Void = { _ in }
    /// What the stop does, after it's written "stop <id>".
    var stopBody: @Sendable () async -> Void = {}
    /// What a scene change does, after it's written "scene <id> <activity>".
    var sceneBody: @Sendable (SceneActivity) async -> Void = { _ in }

    func register(into registry: inout Registry) {
        journal.record("register \(id)")
        registry.add(Note(id: "\(id)"))
    }

    func start(with context: any ModuleContext) async throws {
        journal.record("start \(id)")
        try await body(context)
    }

    func stop() async {
        journal.record("stop \(id)")
        await stopBody()
    }

    func sceneActivityChanged(to activity: SceneActivity) async {
        journal.record("scene \(id) \(activity)")
        await sceneBody(activity)
    }
}

extension Capability where Value == Int {
    /// A capability with one provider.
    static let number = Capability("number")
    /// A capability many modules add to.
    static let numbers = Capability("numbers", allowsManyProviders: true)
}

extension Capability where Value == String {
    /// A capability under the name of ``number`` with another type: a mistake.
    static let numberAsText = Capability("number")
}

/// A log over `sink` that writes every level, dated by a fixed clock.
func testLog(_ sink: InMemoryLogSink, redactor: Redactor? = nil) -> Log {
    Log(category: "test", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
}

/// Returns once `condition` holds, reading it again each time what it read of an observable model changes: no turns
/// counted, no sleeps. The model's change runs on, up to its next wait, before the condition is read again.
@MainActor
func until(_ condition: () -> Bool) async {
    while !condition() {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            withObservationTracking {
                _ = condition()
            } onChange: {
                continuation.resume()
            }
        }
    }
}
