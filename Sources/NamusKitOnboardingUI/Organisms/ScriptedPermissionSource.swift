import NamusKitUI
import Synchronization

/// A stand-in for any permission in tests and previews: the test says what the status is and what the person answers,
/// and the source behaves as the system does.
///
/// ```swift
/// let location = ScriptedPermissionSource(.location, answer: .denied)
/// let onboarding = OnboardingModel(policy: policy, permissions: [location], store: InMemoryKeyValueStore())
/// await onboarding.start()
/// await onboarding.requestPermission()
/// #expect(location.requestCount == 1)
/// ```
///
/// Like the system, it shows its prompt, taking ``answer`` as what the person chose, only while it could still ask:
/// before the person has answered, and, for notifications that arrive quietly, to ask for them in full. Otherwise it
/// returns the status as it is. Like the other fakes, it doesn't log.
public final class ScriptedPermissionSource: PermissionSource {
    private struct State {
        var status: PermissionStatus
        var answer: PermissionStatus
        var failure: (any Error)?
        var requestCount = 0
        var promptCount = 0
    }

    /// The permission it stands in for.
    public let permission: Permission

    private let state: Mutex<State>

    /// Creates a source.
    ///
    /// - Parameters:
    ///   - permission: The permission it stands in for.
    ///   - status: The status at the start: not determined by default.
    ///   - answer: What the person answers when the prompt shows: allowed by default.
    public init(
        _ permission: Permission,
        status: PermissionStatus = .notDetermined,
        answer: PermissionStatus = .authorized
    ) {
        self.permission = permission
        state = Mutex(State(status: status, answer: answer))
    }

    // MARK: Setting it up

    /// What the person answers when the prompt shows.
    public var answer: PermissionStatus {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }

    /// The error ``request()`` throws, or nil for none: a system that couldn't ask.
    public var failure: (any Error)? {
        get { state.withLock { $0.failure } }
        set { state.withLock { $0.failure = newValue } }
    }

    /// Changes the status, as the person does in Settings.
    public func setStatus(_ status: PermissionStatus) {
        state.withLock { $0.status = status }
    }

    // MARK: What the app did

    /// How many times the app asked, whether or not the prompt showed.
    public var requestCount: Int {
        state.withLock { $0.requestCount }
    }

    /// How many times the prompt showed.
    public var promptCount: Int {
        state.withLock { $0.promptCount }
    }

    // MARK: PermissionSource

    /// The status now.
    public var status: PermissionStatus {
        get async {
            state.withLock { $0.status }
        }
    }

    /// Records the request and, if the system could ask now, takes ``answer`` as the person's answer.
    ///
    /// - Throws: ``failure``, when it's set, leaving the status as it was.
    public func request() async throws -> PermissionStatus {
        let failure = state.withLock { state in
            state.requestCount += 1
            return state.failure
        }
        if let failure {
            throw failure
        }
        return state.withLock { state in
            if PermissionState(permission: permission, status: state.status).action == .request {
                state.promptCount += 1
                state.status = state.answer
            }
            return state.status
        }
    }
}
