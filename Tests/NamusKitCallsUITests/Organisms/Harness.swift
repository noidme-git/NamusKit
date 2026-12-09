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

/// Media controls that record what they're asked, and fail what a test says.
final class ScriptedMediaControls: CallMediaControls {
    /// Something the screen asked of the app's media.
    enum Request: Equatable {
        case route(AudioRoute)
        case camera(Bool, UUID)
        case switchCamera(CameraPosition)
        case addParticipant(CallHandle, UUID)
    }

    /// What a test makes the controls fail with.
    struct Failure: Error, Equatable {}

    private struct State {
        var requests: [Request] = []
        var failsRoute = false
        var failsCamera = false
        var failsSwitch = false
        var failsAdding = false
    }

    private let state = Mutex(State())

    /// What the screen asked, in order.
    var requests: [Request] {
        state.withLock { $0.requests }
    }

    /// Makes the named requests fail from now on.
    func fail(route: Bool = false, camera: Bool = false, switchCamera: Bool = false, adding: Bool = false) {
        state.withLock { state in
            state.failsRoute = route
            state.failsCamera = camera
            state.failsSwitch = switchCamera
            state.failsAdding = adding
        }
    }

    func selectAudioRoute(_ route: AudioRoute) async throws {
        try record(.route(route)) { $0.failsRoute }
    }

    func setCameraOn(_ isOn: Bool, for call: Call) async throws {
        try record(.camera(isOn, call.id)) { $0.failsCamera }
    }

    func switchCamera(to position: CameraPosition) async throws {
        try record(.switchCamera(position)) { $0.failsSwitch }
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

/// Media controls with only the one requirement, for an app without video or group calls.
struct RouteOnlyControls: CallMediaControls {
    func selectAudioRoute(_ route: AudioRoute) async throws {}
}

/// A call center with no system screen and no media, a model over it, and the clock both run on.
@MainActor
struct Harness {
    let clock: ManualClock
    let center: CallCenter
    let media = ScriptedMediaControls()
    let model: CallScreenModel

    init(
        callWaiting: CallCenter.CallWaiting = .off,
        controlPolicy: CallControlPolicy = CallControlPolicy(),
        presentationPolicy: CallPresentationPolicy = CallPresentationPolicy(),
        qualityPolicy: ConnectionQualityPolicy = ConnectionQualityPolicy(),
        directory: some ParticipantDirectory = TestDirectory(),
        log: Log = .disabled,
        startsModel: Bool = true
    ) {
        let clock = ManualClock()
        self.clock = clock
        center = CallCenter(
            system: InAppCallSystem(),
            media: SilentMediaEngine(),
            policy: CallCenter.Policy(callWaiting: callWaiting),
            clock: clock,
            now: { clock.date }
        )
        model = CallScreenModel(
            center: center,
            directory: directory,
            media: media,
            controlPolicy: controlPolicy,
            presentationPolicy: presentationPolicy,
            qualityPolicy: qualityPolicy,
            clock: clock,
            now: { clock.date },
            log: log
        )
        if startsModel {
            model.start()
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
