import Foundation
import NamusKitCalls
import NamusKitCallsUI
import NamusKitCore
import NamusKitTesting
import Synchronization

/// A media engine that starts and stops nothing: the center's calls go through their states without media.
final class SilentMediaEngine: CallMediaEngine {
    func start(_ call: Call) async throws {}
    func stop(_ call: Call) async {}
    func setMuted(_ isMuted: Bool, for call: Call) async {}
    func setHeld(_ isOnHold: Bool, for call: Call) async {}
    func startAudio() async {}
    func stopAudio() async {}
}

/// Media controls that record what they're asked, fail what a test says, and report where the sound plays as a test
/// says.
final class ScriptedMediaService: CallMediaService {
    /// Something the screen asked of the app's media.
    enum Request: Equatable {
        case output(AudioOutput)
        case camera(Bool, UUID)
        case selectCamera(CameraPosition)
        case addParticipant(CallHandle, UUID)
    }

    /// What a test makes the controls fail with.
    struct Failure: Error, Equatable {}

    private struct State {
        var requests: [Request] = []
        var outputReaders: [AsyncStream<AudioOutputs>.Continuation] = []
        var failsOutput = false
        var failsCamera = false
        var failsSwitch = false
        var failsAdding = false
    }

    private let state = Mutex(State())

    /// What the screen asked, in order.
    var requests: [Request] {
        state.withLock { $0.requests }
    }

    /// Says the sound plays on `current` and can go to `available`, to every reader.
    func report(_ current: AudioOutput, available: [AudioOutput]) {
        let outputs = AudioOutputs(current: current, available: available)
        for reader in state.withLock({ $0.outputReaders }) {
            reader.yield(outputs)
        }
    }

    func audioOutputs() async -> AsyncStream<AudioOutputs> {
        let (stream, continuation) = AsyncStream.makeStream(of: AudioOutputs.self)
        state.withLock { $0.outputReaders.append(continuation) }
        return stream
    }

    /// Makes the named requests fail from now on.
    func fail(output: Bool = false, camera: Bool = false, selectCamera: Bool = false, adding: Bool = false) {
        state.withLock { state in
            state.failsOutput = output
            state.failsCamera = camera
            state.failsSwitch = selectCamera
            state.failsAdding = adding
        }
    }

    func selectAudioOutput(_ output: AudioOutput) async throws {
        try record(.output(output)) { $0.failsOutput }
    }

    func setCameraOn(_ isOn: Bool, for call: Call) async throws {
        try record(.camera(isOn, call.id)) { $0.failsCamera }
    }

    func selectCamera(_ position: CameraPosition) async throws {
        try record(.selectCamera(position)) { $0.failsSwitch }
    }

    func addParticipant(_ handle: CallHandle, to call: Call) async throws {
        try record(.addParticipant(handle, call.id)) { $0.failsAdding }
    }

    private func record(_ request: Request, failsIf fails: (State) -> Bool) throws {
        let failing = state.withLock { state in
            state.requests.append(request)
            return fails(state)
        }
        if failing {
            throw Failure()
        }
    }
}

/// A media service with only its requirements, for an app without video or group calls: the sound always plays at the
/// receiver, and can go to the speaker.
struct OutputOnlyService: CallMediaService {
    func audioOutputs() async -> AsyncStream<AudioOutputs> {
        AsyncStream { continuation in
            continuation.yield(AudioOutputs(current: .receiver, available: [.receiver, .speaker]))
            continuation.finish()
        }
    }

    func selectAudioOutput(_ output: AudioOutput) async throws {}
}

/// A media service whose every request waits until the test lets it finish, as a camera takes a while to start on a
/// device: for tests of what happens while an action waits.
final class SuspendingMediaService: CallMediaService {
    /// Something the screen asked, waiting to finish.
    typealias Request = ScriptedMediaService.Request

    private struct State {
        var requests: [Request] = []
        var waiting: [CheckedContinuation<Void, any Error>] = []
        var arrivals: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// What the screen asked, in order, finished or not.
    var requests: [Request] {
        state.withLock { $0.requests }
    }

    /// Waits until `count` requests have come in.
    func waitForRequests(_ count: Int) async {
        while true {
            let arrived: Bool = state.withLock { $0.requests.count >= count }
            if arrived { return }
            await withCheckedContinuation { continuation in
                let isThere = state.withLock { state in
                    guard state.requests.count < count else { return true }
                    state.arrivals.append(continuation)
                    return false
                }
                if isThere {
                    continuation.resume()
                }
            }
        }
    }

    /// Lets every request that waits finish, successfully.
    func finishAll() {
        for continuation in takeWaiting() {
            continuation.resume()
        }
    }

    /// Makes every request that waits finish by throwing `error`, as a device's media does when it stops meanwhile.
    func failAll(with error: some Error = ScriptedMediaService.Failure()) {
        for continuation in takeWaiting() {
            continuation.resume(throwing: error)
        }
    }

    private func takeWaiting() -> [CheckedContinuation<Void, any Error>] {
        state.withLock { state in
            defer { state.waiting = [] }
            return state.waiting
        }
    }

    func audioOutputs() async -> AsyncStream<AudioOutputs> {
        AsyncStream { $0.finish() }
    }

    func selectAudioOutput(_ output: AudioOutput) async throws {
        try await hold(.output(output))
    }

    func setCameraOn(_ isOn: Bool, for call: Call) async throws {
        try await hold(.camera(isOn, call.id))
    }

    func selectCamera(_ position: CameraPosition) async throws {
        try await hold(.selectCamera(position))
    }

    func addParticipant(_ handle: CallHandle, to call: Call) async throws {
        try await hold(.addParticipant(handle, call.id))
    }

    private func hold(_ request: Request) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let arrivals = state.withLock { state in
                state.requests.append(request)
                state.waiting.append(continuation)
                defer { state.arrivals = [] }
                return state.arrivals
            }
            for arrival in arrivals {
                arrival.resume()
            }
        }
    }
}

/// A call center with no system screen and no media, a model over it, and the clock both run on.
///
/// Its control policy allows video, unlike the default, as most tests use the camera.
@MainActor
struct Harness {
    let clock: ManualClock
    let center: CallCenter
    let media = ScriptedMediaService()
    let model: CallScreenModel

    init(
        callWaiting: CallCenter.CallWaiting = .off,
        controlPolicy: CallControlPolicy = CallControlPolicy(allowsVideo: true),
        presentationPolicy: CallPresentationPolicy = CallPresentationPolicy(),
        qualityPolicy: ConnectionQualityPolicy = ConnectionQualityPolicy(),
        directory: some ParticipantDirectory = TestDirectory(),
        log: Log = .disabled,
        service: (any CallMediaService)? = nil,
        startsModel: Bool = true
    ) async {
        let clock = ManualClock()
        self.clock = clock
        center = CallCenter(
            system: InAppCallSystem(),
            media: SilentMediaEngine(),
            policy: CallCenter.Policy(callWaiting: callWaiting),
            clock: clock,
            now: { clock.date }
        )
        let chosenService: any CallMediaService = service ?? media
        model = CallScreenModel(
            center: center,
            directory: directory,
            service: chosenService,
            controlPolicy: controlPolicy,
            presentationPolicy: presentationPolicy,
            qualityPolicy: qualityPolicy,
            clock: clock,
            now: { clock.date },
            log: log
        )
        if startsModel {
            await model.start()
        }
    }

    /// Starts a call from this device, through the center as another screen would.
    @discardableResult
    func dial(_ handle: CallHandle = sam, hasVideo: Bool = false) async throws -> Call {
        try await center.startCall(to: handle, hasVideo: hasVideo)
    }

    /// Rings a call to this device.
    @discardableResult
    func ring(_ handle: CallHandle = ana, displayName: String? = nil, hasVideo: Bool = false) async throws -> Call {
        try await center.reportIncomingCall(IncomingCall(
            id: UUID(),
            handle: handle,
            displayName: displayName,
            hasVideo: hasVideo
        ))
    }

    /// Starts a call from this device that the other side answers and that connects.
    @discardableResult
    func connectedCall(_ handle: CallHandle = sam, hasVideo: Bool = false) async throws -> Call {
        let call = try await dial(handle, hasVideo: hasVideo)
        center.reportAnswered(call.id)
        center.reportConnected(call.id)
        return call
    }

    /// The app's media says the sound plays on `current` and can go to `available`; returns once the model shows it.
    func report(_ current: AudioOutput, available: [AudioOutput]) async -> Bool {
        media.report(current, available: available)
        let outputs = AudioOutputs(current: current, available: available)
        return await eventually {
            model.audioOutput == outputs.current && model.availableAudioOutputs == outputs.available
        }
    }

    /// Waits until the model shows `id` in `state`.
    func waitUntilShown(_ id: UUID, _ state: CallState) async -> Bool {
        await eventually { model.call?.id == id && model.call?.state == state }
    }

    /// Waits until the model shows a call's end.
    func waitUntilEndShows() async -> Bool {
        await eventually {
            if case .ended = model.status { true } else { false }
        }
    }
}

/// How many turns other tasks get before a test decides: far beyond what any change here takes.
let settleTurns = 10_000

/// Lets other tasks run until `condition` holds, without sleeping: true once it holds, false if it never does within
/// ``settleTurns`` turns.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<settleTurns {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Lets other tasks run for a while, for a test that checks something doesn't happen: as many turns as
/// ``eventually(_:)`` allows a change that does happen.
@MainActor
func settle() async {
    for _ in 0..<settleTurns {
        await Task.yield()
    }
}
