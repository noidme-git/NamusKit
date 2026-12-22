import Foundation
import NamusKitCalls
import NamusKitRTC

// What the person does with the calls' media beyond the center: where the sound plays, over the calls' CallAudio, and
// the camera, as each call's video track. NamusKitCalls names where the sound plays as a person picks it, and
// NamusKitRTC the devices themselves: this is the one place the two meet.
extension PeerCallMedia: CallMediaService {
    /// Where the calls' sound plays and where else it can go: now, then after each change of the audio route, until
    /// the task reading the stream is cancelled. A route on a device a call screen doesn't offer, such as AirPlay,
    /// isn't reported; with no call audio, as when the app runs its audio session itself, nothing is.
    public func audioOutputs() async -> AsyncStream<AudioOutputs> {
        guard let audio else {
            log.debug("No call audio: where the sound plays isn't reported")
            return AsyncStream { $0.finish() }
        }
        let routes = await audio.routes()
        let (stream, continuation) = AsyncStream.makeStream(of: AudioOutputs.self, bufferingPolicy: .bufferingNewest(1))
        let log = log
        let task = Task {
            for await route in routes {
                guard let outputs = AudioOutputs(route: route, available: await audio.availableOutputs()) else {
                    log.debug("The sound plays on a device a call screen doesn't offer: not reported")
                    continue
                }
                continuation.yield(outputs)
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Sends the calls' sound to `output`: to the first device of its kind that can take it.
    ///
    /// - Throws: `RTCError.audioPortUnavailable` when there's none, as when headphones were unplugged a moment before,
    ///   or when the media has no call audio; the audio session's errors.
    public func selectAudioOutput(_ output: AudioOutput) async throws(RTCError) {
        guard let audio else {
            log.warning("No call audio to move the sound of")
            throw .audioPortUnavailable
        }
        guard let port = await audio.availableOutputs().first(where: { AudioOutput($0) == output }) else {
            log.warning("The sound can't go to the \(public: output.logName): there's none")
            throw .audioPortUnavailable
        }
        log.info("The calls' sound goes to the \(public: output.logName)")
        try await audio.selectOutput(port)
    }

    /// Turns this device's camera on or off in `call`: its video track is added or removed, as by
    /// ``setVideo(_:for:)``.
    ///
    /// - Throws: `RTCError.sessionNotFound` when the call has no session. The session's errors.
    public func setCameraOn(_ isOn: Bool, for call: Call) async throws(RTCError) {
        try await setVideo(isOn, for: call.id)
    }
}

extension AudioOutput {
    /// Where the sound plays, as a person picks it, on a device of kind `port`; nil for a kind a call screen doesn't
    /// offer: AirPlay, a microphone, or anything else.
    init?(_ port: AudioPort) {
        switch port {
        case .receiver: self = .receiver
        case .speaker: self = .speaker
        case .wiredHeadset, .usb: self = .headphones
        case .bluetoothHandsFree, .bluetoothA2DP, .bluetoothLowEnergy: self = .bluetooth
        case .car: self = .car
        case .builtInMicrophone, .airPlay, .other: return nil
        }
    }

    /// The output's name, for logs: its kind, never a device's own name.
    fileprivate var logName: String {
        switch self {
        case .receiver: "receiver"
        case .speaker: "speaker"
        case .headphones: "headphones"
        case .bluetooth: "bluetooth"
        case .car: "car"
        }
    }
}

extension AudioOutputs {
    /// Where the sound plays on `route`, and can go among the devices `available`; nil when it plays on a device a call
    /// screen doesn't offer.
    init?(route: AudioRoute, available: [AudioPort]) {
        guard let current = route.outputs.first.flatMap(AudioOutput.init) else { return nil }
        self.init(current: current, available: available.compactMap(AudioOutput.init))
    }
}
