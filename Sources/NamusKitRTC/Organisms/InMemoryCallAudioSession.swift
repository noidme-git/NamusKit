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
        /// ``setPreferredInput(_:)``.
        case setPreferredInput
    }

    private struct State {
        var configurations: [AudioSessionConfiguration] = []
        var activations: [Bool] = []
        var speakerChanges: [Bool] = []
        var preferredInputs: [AudioPort?] = []
        var route: AudioRoute
        var inputs: [AudioPort]
        var failures: [Operation: RTCError] = [:]
    }

    private let state: Mutex<State>
    private let stream: AsyncStream<AudioSessionEvent>
    private let continuation: AsyncStream<AudioSessionEvent>.Continuation

    /// Creates a session whose sound plays at the receiver, or on `route`, with only the device's own microphone to
    /// carry it, or the devices `inputs` name.
    public init(
        route: AudioRoute = AudioRoute(outputs: [.receiver], inputs: [.builtInMicrophone]),
        inputs: [AudioPort] = [.builtInMicrophone]
    ) {
        state = Mutex(State(route: route, inputs: inputs))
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

    /// Each device preferred for the call, by kind, or nil for the system's choice, in order.
    public var preferredInputs: [AudioPort?] {
        state.withLock { $0.preferredInputs }
    }

    /// Sets the route, without an event.
    public func setRoute(_ route: AudioRoute) {
        state.withLock { $0.route = route }
    }

    /// Sets the devices that can carry the call both ways, as when a headset is connected, without an event.
    public func setInputs(_ inputs: [AudioPort]) {
        state.withLock { $0.inputs = inputs }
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

    /// Records the change, and moves the route's output to the speaker, or back to the device the route's input is:
    /// the receiver for the device's own microphone.
    public func setSpeaker(_ isOn: Bool) async throws(RTCError) {
        try state.withLock { state throws(RTCError) in
            if let error = state.failures.removeValue(forKey: .setSpeaker) { throw error }
            state.speakerChanges.append(isOn)
            state.route.outputs = [isOn ? .speaker : Self.output(of: state.route.inputs.first)]
        }
    }

    /// The devices that can carry the call both ways now.
    public func availableInputs() async -> [AudioPort] {
        state.withLock { $0.inputs }
    }

    /// Records the choice, and has the device carry the call both ways, its output unless the speaker is on; nil
    /// chooses the device's own microphone and receiver.
    public func setPreferredInput(_ port: AudioPort?) async throws(RTCError) {
        try state.withLock { state throws(RTCError) in
            if let error = state.failures.removeValue(forKey: .setPreferredInput) { throw error }
            guard port.map(state.inputs.contains) ?? true else { throw .audioPortUnavailable }
            state.preferredInputs.append(port)
            let input = port ?? .builtInMicrophone
            state.route.inputs = [input]
            if state.route.outputs.first != .speaker {
                state.route.outputs = [Self.output(of: input)]
            }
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

    /// Where the sound plays when `input` records it: the receiver for the device's own microphone, else the device.
    private static func output(of input: AudioPort?) -> AudioPort {
        switch input {
        case nil, .builtInMicrophone?: .receiver
        case let device?: device
        }
    }
}
