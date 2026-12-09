import Synchronization

/// An audio session in memory, for tests, previews and the Mac: it records what it's asked, and reports the events a
/// test gives it. It doesn't log.
public final class InMemoryCallAudioSession: CallAudioSession {
    /// An operation a test can make fail.
    public enum Operation: Sendable, Hashable {
        /// ``configure(_:)``.
        case configure
        /// ``setActive(_:)``.
        case setActive
        /// ``setSpeaker(_:)``.
        case setSpeaker
    }

    private struct State {
        var configurations: [AudioSessionConfiguration] = []
        var activations: [Bool] = []
        var speakerChanges: [Bool] = []
        var route: AudioRoute
        var failures: [Operation: RTCError] = [:]
    }

    private let state: Mutex<State>
    private let stream: AsyncStream<AudioSessionEvent>
    private let continuation: AsyncStream<AudioSessionEvent>.Continuation

    /// Creates a session whose sound plays at the receiver, or on `route`.
    public init(route: AudioRoute = AudioRoute(outputs: [.receiver], inputs: [.builtInMicrophone])) {
        state = Mutex(State(route: route))
        (stream, continuation) = AsyncStream.makeStream()
    }

    /// The configurations set, in order.
    public var configurations: [AudioSessionConfiguration] {
        state.withLock { $0.configurations }
    }

    /// Each time the session was turned on (true) or off (false), in order.
    public var activations: [Bool] {
        state.withLock { $0.activations }
    }

    /// Each time the speaker was asked for (true) or let go (false), in order.
    public var speakerChanges: [Bool] {
        state.withLock { $0.speakerChanges }
    }

    /// Sets the route, without an event.
    public func setRoute(_ route: AudioRoute) {
        state.withLock { $0.route = route }
    }

    /// Makes the next `operation` fail with `error`.
    public func failNext(_ operation: Operation, with error: RTCError) {
        state.withLock { $0.failures[operation] = error }
    }

    /// Reports `event`, as the system would.
    public func emit(_ event: AudioSessionEvent) {
        continuation.yield(event)
    }

    /// Stops reporting events.
    public func finish() {
        continuation.finish()
    }

    /// Records the configuration.
    public func configure(_ configuration: AudioSessionConfiguration) async throws(RTCError) {
        try state.withLock { state throws(RTCError) in
            if let error = state.failures.removeValue(forKey: .configure) { throw error }
            state.configurations.append(configuration)
        }
    }

    /// Records the activation.
    public func setActive(_ isActive: Bool) async throws(RTCError) {
        try state.withLock { state throws(RTCError) in
            if let error = state.failures.removeValue(forKey: .setActive) { throw error }
            state.activations.append(isActive)
        }
    }

    /// Records the change, and moves the route's first output to the speaker or back to the receiver.
    public func setSpeaker(_ isOn: Bool) async throws(RTCError) {
        try state.withLock { state throws(RTCError) in
            if let error = state.failures.removeValue(forKey: .setSpeaker) { throw error }
            state.speakerChanges.append(isOn)
            state.route.outputs = [isOn ? .speaker : .receiver]
        }
    }

    /// The route as it stands.
    public func currentRoute() async -> AudioRoute {
        state.withLock { $0.route }
    }

    /// The events a test emits.
    public func events() async -> AsyncStream<AudioSessionEvent> {
        stream
    }
}
