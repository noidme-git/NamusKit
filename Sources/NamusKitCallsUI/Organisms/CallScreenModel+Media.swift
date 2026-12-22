import Foundation
import NamusKitCalls
import NamusKitCore

// The microphone, where the sound plays and the camera: what goes to the center, and what waits on the app's
// CallMediaService. An action that waits keeps its result, or its failure, only while its call is live, and a
// control's second tap in a call while its first is under way there is ignored.
extension CallScreenModel {
    // MARK: Microphone, sound and camera

    /// Mutes or unmutes the microphone in the call the screen shows. Doing what's done already does nothing.
    public func setMuted(_ isMuted: Bool) {
        let action = isMuted ? "mute" : "unmute"
        guard let shown = allowedShownCall(for: .mute, operation: .mute) else { return }
        guard shown.isMuted != isMuted else {
            log.debug("Call \(redacted: shown.id) is \(public: action)d already")
            return
        }
        log.info("\(public: isMuted ? "Muting" : "Unmuting") call \(redacted: shown.id)")
        do throws(CallError) {
            try center.setMuted(isMuted, for: shown.id)
        } catch {
            fail(.mute, error, call: shown.id)
        }
    }

    /// Puts the call's sound on the loudspeaker, or takes it off: back where it went before, if that's still there,
    /// else to a device the person connected, else to the earpiece. Taking it off while it isn't on the speaker does
    /// nothing.
    public func setSpeakerOn(_ isOn: Bool) async {
        guard !isOn else {
            await selectAudioOutput(.speaker)
            return
        }
        guard audioOutput == .speaker else {
            log.debug("The sound isn't on the speaker: it stays on the \(public: audioOutput.logName)")
            return
        }
        guard let output = outputOffSpeaker else {
            log.warning("The sound has nowhere to go but the speaker")
            refuse(.audioOutput, .notAllowed(.speaker))
            return
        }
        log.debug("Off the speaker, the sound goes to the \(public: output.logName)")
        await selectAudioOutput(output)
    }

    /// Sends the call's sound to `output`, one of the ``availableAudioOutputs``. Choosing the one in use does nothing,
    /// and so does choosing one while the sound is still moving.
    public func selectAudioOutput(_ output: AudioOutput) async {
        guard let shown = allowedShownCall(for: .speaker, operation: .audioOutput) else { return }
        guard availableAudioOutputs.contains(output) else {
            refuse(.audioOutput, .outputUnavailable(output))
            return
        }
        guard output != audioOutput else {
            log.debug("The sound goes to the \(public: output.logName) already")
            return
        }
        guard begin(.speaker, in: shown.id) else { return }
        defer { finish(.speaker, in: shown.id) }
        log.info("Moving the sound of call \(redacted: shown.id) to the \(public: output.logName)")
        do {
            try await service.selectAudioOutput(output)
        } catch {
            guard isLive(shown.id, after: "moving the sound") else { return }
            fail(.audioOutput, error, call: shown.id)
            return
        }
        guard isLive(shown.id, after: "moving the sound") else { return }
        moveAudio(to: output)
        refresh()
    }

    /// Turns the camera on or off in the call the screen shows. Turning it on in a voice call makes it a video call.
    /// Doing what's done already does nothing, and so does a second tap while the camera is still turning.
    public func setCameraOn(_ isOn: Bool) async {
        guard isOn != isCameraOn else {
            log.debug("The camera is \(public: isOn ? "on" : "off") already")
            return
        }
        guard let shown = allowedShownCall(for: .camera, operation: .camera) else { return }
        log.info("Turning the camera \(public: isOn ? "on" : "off") in call \(redacted: shown.id)")
        guard await turnCamera(on: isOn, in: shown), isOn, center.call(shown.id)?.hasVideo == false else { return }
        do throws(CallError) {
            try center.setVideo(true, for: shown.id)
        } catch {
            fail(.camera, error, call: shown.id)
        }
    }

    /// Switches to the other camera in the call the screen shows. A second tap while the camera is still switching
    /// does nothing, so two quick taps can't both pick the same camera.
    public func flipCamera() async {
        guard let shown = allowedShownCall(for: .flipCamera, operation: .flipCamera) else { return }
        guard begin(.flipCamera, in: shown.id) else { return }
        defer { finish(.flipCamera, in: shown.id) }
        let position = cameraPosition.flipped
        log.info("Switching to the \(public: position.logName) camera in call \(redacted: shown.id)")
        do {
            try await service.selectCamera(position)
        } catch {
            guard isLive(shown.id, after: "switching cameras") else { return }
            fail(.flipCamera, error, call: shown.id)
            return
        }
        guard isLive(shown.id, after: "switching cameras") else { return }
        cameraPosition = position
    }

    // MARK: Waiting on the app's media

    /// A control's action that waits on the app's media, in the call it was asked for.
    struct ControlAction: Hashable {
        /// The control tapped.
        var control: CallControl
        /// The call it was tapped in.
        var callID: UUID
    }

    /// Where the sound goes off the speaker: where it went before, if that's still there; else a device the person
    /// connected, else the earpiece.
    var outputOffSpeaker: AudioOutput? {
        if let outputBeforeSpeaker, outputBeforeSpeaker != .speaker,
           availableAudioOutputs.contains(outputBeforeSpeaker) {
            return outputBeforeSpeaker
        }
        let preferred: [AudioOutput] = [.bluetooth, .car, .headphones, .receiver]
        return preferred.first(where: availableAudioOutputs.contains)
    }

    /// Notes that the sound goes to `output`, and where it went before, if it moves onto the speaker.
    func moveAudio(to output: AudioOutput) {
        if output == .speaker, audioOutput != .speaker {
            outputBeforeSpeaker = audioOutput
        }
        audioOutput = output
    }

    /// Turns the camera on or off in `call` through the app's media, and returns whether it did, for a call that's
    /// still live when it's done. A request while another is under way does nothing, and returns false.
    @discardableResult
    func turnCamera(on isOn: Bool, in call: Call) async -> Bool {
        guard begin(.camera, in: call.id) else { return false }
        defer { finish(.camera, in: call.id) }
        do {
            try await service.setCameraOn(isOn, for: call)
        } catch {
            guard isLive(call.id, after: "turning the camera") else { return false }
            fail(.camera, error, call: call.id)
            return false
        }
        guard isLive(call.id, after: "turning the camera") else { return false }
        if isOn {
            cameraCallID = call.id
        } else if cameraCallID == call.id {
            cameraCallID = nil
        }
        log.debug("The camera is \(public: isOn ? "on" : "off") in call \(redacted: call.id)")
        refresh()
        return true
    }

    /// Marks `control`'s action in call `id` as under way, unless one already is: then it says so and returns false.
    /// An action still under way in another call, one that ended, doesn't hold this one back.
    func begin(_ control: CallControl, in id: UUID) -> Bool {
        guard controlsInFlight.insert(ControlAction(control: control, callID: id)).inserted else {
            log.debug("""
                The \(public: control.logName) control's last action in call \(redacted: id) is still under way: \
                this one is ignored
                """)
            return false
        }
        return true
    }

    /// Marks `control`'s action in call `id` as done.
    func finish(_ control: CallControl, in id: UUID) {
        controlsInFlight.remove(ControlAction(control: control, callID: id))
    }

    /// Whether call `id` is still live once an action's wait on the app's media is over; if not, the action's result
    /// is dropped, as the screen already shows how the call ended.
    func isLive(_ id: UUID, after action: String) -> Bool {
        guard center.call(id) == nil else { return true }
        log.debug("Call \(redacted: id) ended while \(public: action): what it did is dropped")
        return false
    }
}
