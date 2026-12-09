import Foundation
import NamusKitCore
import NamusKitUI
import Synchronization
@testable import NamusKitOnboardingUI

/// The flows the tests use, the logs they read, and the stores they share.
@MainActor
struct World {
    let store = InMemoryKeyValueStore()
    let sink = InMemoryLogSink()
    let notifications: ScriptedPermissionSource
    let contacts: ScriptedPermissionSource
    let location: ScriptedPermissionSource

    /// The key every model in the tests saves its progress under.
    static let key = "onboarding.progress"

    init(
        notifications: PermissionStatus = .notDetermined,
        contacts: PermissionStatus = .notDetermined,
        location: PermissionStatus = .notDetermined
    ) {
        self.notifications = ScriptedPermissionSource(.notifications, status: notifications)
        self.contacts = ScriptedPermissionSource(.contacts, status: contacts)
        self.location = ScriptedPermissionSource(.location, status: location)
    }

    /// A log over the world's sink that writes every level, with a redactor, as an app's would.
    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(repeating: 7, count: 32)))
    }

    /// Every step there is, in the order most apps show them.
    static let fullFlow = OnboardingPolicy(
        steps: [
            .welcome, .profile, .permission(.notifications), .permission(.contacts), .permission(.location), .finish
        ],
        optionalSteps: [.profile]
    )

    /// A model over the world's sources, store and log.
    func model(_ policy: OnboardingPolicy = World.fullFlow) -> OnboardingModel {
        OnboardingModel(
            policy: policy,
            permissions: [notifications, contacts, location],
            store: store,
            key: World.key,
            log: log
        )
    }

    /// The progress saved in the store; nil when none is.
    var savedProgress: OnboardingProgress? {
        store.load(World.key).flatMap { try? JSONDecoder().decode(OnboardingProgress.self, from: $0) }
    }

    /// The entries written at `level`, or at every level.
    func entries(at level: LogLevel? = nil) -> [LogEntry] {
        sink.entries.filter { level == nil || $0.level == level }
    }
}

/// A permission source whose prompt stays up until the test answers it, to act while it shows, and whose status reads
/// can be held, to act while one is under way.
final class GatedPermissionSource: PermissionSource {
    private struct State {
        var status: PermissionStatus
        var isAsked = false
        var prompt: CheckedContinuation<PermissionStatus, Never>?
        var askWaiters: [CheckedContinuation<Void, Never>] = []
        var holdsReads = false
        var heldReads: [(reader: CheckedContinuation<PermissionStatus, Never>, status: PermissionStatus)] = []
        var readWaiters: [CheckedContinuation<Void, Never>] = []
    }

    let permission: Permission
    private let state: Mutex<State>

    init(_ permission: Permission, status: PermissionStatus = .notDetermined) {
        self.permission = permission
        state = Mutex(State(status: status))
    }

    /// The status as it is when the read begins, returned at once, or, while reads are held, once they're released.
    var status: PermissionStatus {
        get async {
            await withCheckedContinuation { reader in
                typealias Outcome = (now: PermissionStatus?, waiters: [CheckedContinuation<Void, Never>])
                let (now, waiters) = state.withLock { state -> Outcome in
                    guard state.holdsReads else { return (state.status, []) }
                    state.heldReads.append((reader, state.status))
                    defer { state.readWaiters = [] }
                    return (nil, state.readWaiters)
                }
                if let now {
                    reader.resume(returning: now)
                }
                waiters.forEach { $0.resume() }
            }
        }
    }

    /// Holds every status read from now on until ``releaseReads()``; each returns the status as it began.
    func holdReads() {
        state.withLock { $0.holdsReads = true }
    }

    /// Returns once a read is held.
    func waitUntilReading() async {
        await withCheckedContinuation { continuation in
            let isReading = state.withLock { state in
                if state.heldReads.isEmpty {
                    state.readWaiters.append(continuation)
                }
                return !state.heldReads.isEmpty
            }
            if isReading {
                continuation.resume()
            }
        }
    }

    /// Lets the held reads return, and the next ones return at once.
    func releaseReads() {
        let held = state.withLock { state in
            state.holdsReads = false
            defer { state.heldReads = [] }
            return state.heldReads
        }
        for read in held {
            read.reader.resume(returning: read.status)
        }
    }

    func request() async throws -> PermissionStatus {
        await withCheckedContinuation { continuation in
            let waiters = state.withLock { state in
                state.prompt = continuation
                state.isAsked = true
                defer { state.askWaiters = [] }
                return state.askWaiters
            }
            waiters.forEach { $0.resume() }
        }
    }

    /// Returns once the prompt is showing.
    func waitUntilAsked() async {
        await withCheckedContinuation { continuation in
            let isAsked = state.withLock { state in
                if !state.isAsked {
                    state.askWaiters.append(continuation)
                }
                return state.isAsked
            }
            if isAsked {
                continuation.resume()
            }
        }
    }

    /// Changes the status, as the person does in Settings, without answering the prompt.
    func setStatus(_ status: PermissionStatus) {
        state.withLock { $0.status = status }
    }

    /// Answers the prompt showing with `status`.
    func answer(_ status: PermissionStatus) {
        let prompt = state.withLock { state in
            state.status = status
            state.isAsked = false
            defer { state.prompt = nil }
            return state.prompt
        }
        prompt?.resume(returning: status)
    }
}

/// An error a source throws when the system couldn't ask.
struct PromptUnavailable: Error {}
