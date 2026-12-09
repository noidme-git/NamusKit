import Foundation
import NamusKitCalls
import NamusKitCore

extension CallScreenModel {
    // MARK: Starting, answering and ending

    /// Starts a call to the person with `handle`, which the screen shows full screen as it rings.
    ///
    /// The call takes the person's name to the system's call screen when the presentation policy allows. A video call
    /// turns the camera on once it has started, unless it ended meanwhile. A call the center won't start, such as one
    /// during another without call waiting, leaves a ``failure``.
    ///
    /// - Parameters:
    ///   - handle: Who to call, as their calls carry them.
    ///   - hasVideo: Whether it's a video call; false by default. Refused when the control policy doesn't allow video.
    public func startCall(to handle: CallHandle, hasVideo: Bool = false) async {
        log.info("Starting a \(public: hasVideo ? "video" : "voice") call to \(redacted: handle.value)")
        if hasVideo, !controlPolicy.allowsVideo {
            refuse(.startCall, .notAllowed(.camera))
            return
        }
        if isMinimized {
            isMinimized = false
            refresh()
        }
        let name = presentationPolicy.showsNamesOnSystemScreen ? directory.participant(for: handle)?.name : nil
        let started: Call
        do throws(CallError) {
            started = try await center.startCall(to: handle, displayName: name, hasVideo: hasVideo)
        } catch {
            fail(.startCall, error)
            return
        }
        log.info("Started call \(redacted: started.id)")
        guard hasVideo else { return }
        guard center.call(started.id) != nil else {
            log.debug("Call \(redacted: started.id) ended as it started: the camera stays off")
            return
        }
        await turnCamera(on: true, in: started)
    }

    /// Answers the call ringing here: the one the screen shows, or the one waiting beside it, which puts the other on
    /// hold or ends it, as the center's call waiting says.
    ///
    /// - Parameter withCamera: Whether a video call turns this device's camera on as it's answered; true by default.
    ///   False answers with the camera off, for the person to turn on later with ``setCameraOn(_:)``. A voice call
    ///   never turns it on.
    public func answer(withCamera: Bool = true) async {
        guard let ringing = callRingingHere else {
            log.warning("Nothing rings here to answer")
            return
        }
        log.info("Answering call \(redacted: ringing.id)")
        do throws(CallError) {
            try center.answer(ringing.id)
        } catch {
            fail(.answer, error, call: ringing.id)
            return
        }
        if isMinimized {
            isMinimized = false
            refresh()
        }
        guard ringing.hasVideo, controlPolicy.allowsVideo else { return }
        guard withCamera else {
            log.debug("Answered video call \(redacted: ringing.id) with the camera off")
            return
        }
        guard cameraCallID != ringing.id else { return }
        await turnCamera(on: true, in: ringing)
    }

    /// Declines the call ringing here: the one the screen shows, or the one waiting beside it.
    public func decline() {
        guard let ringing = callRingingHere else {
            log.warning("Nothing rings here to decline")
            return
        }
        log.info("Declining call \(redacted: ringing.id)")
        do throws(CallError) {
            try center.end(ringing.id)
        } catch {
            fail(.decline, error, call: ringing.id)
        }
    }

    /// Ends the call the screen shows: hangs up, cancels a call still ringing at the other end, or declines one ringing
    /// here. While a call's end shows, closes it.
    public func end() {
        guard let shown = liveShownCall else {
            if ending != nil {
                close()
            } else {
                log.warning("No call to end")
            }
            return
        }
        log.info("Ending call \(redacted: shown.id)")
        do throws(CallError) {
            try center.end(shown.id)
        } catch {
            fail(.end, error, call: shown.id)
        }
    }

    /// Puts the call on hold beside the one shown back on, which puts the shown one on hold, or ends it, as the
    /// center's call waiting says.
    public func swapCalls() {
        guard let waiting = waitingCall, waiting.status == .onHold else {
            log.warning("No call on hold to swap to")
            return
        }
        log.info("Swapping to call \(redacted: waiting.id), on hold")
        do throws(CallError) {
            try center.setHeld(false, for: waiting.id)
        } catch {
            fail(.swapCalls, error, call: waiting.id)
        }
    }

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
            await selectAudioRoute(.speaker)
            return
        }
        guard audioRoute == .speaker else {
            log.debug("The sound isn't on the speaker: it stays on the \(public: audioRoute.logName)")
            return
        }
        guard let route = routeOffSpeaker else {
            log.warning("The sound has nowhere to go but the speaker")
            refuse(.audioRoute, .notAllowed(.speaker))
            return
        }
        log.debug("Off the speaker, the sound goes to the \(public: route.logName)")
        await selectAudioRoute(route)
    }

    /// Sends the call's sound to `route`, one of the ``availableAudioRoutes``. Choosing the route in use does nothing,
    /// and so does choosing one while the sound is still moving.
    public func selectAudioRoute(_ route: AudioRoute) async {
        guard let shown = allowedShownCall(for: .speaker, operation: .audioRoute) else { return }
        guard availableAudioRoutes.contains(route) else {
            refuse(.audioRoute, .routeUnavailable(route))
            return
        }
        guard route != audioRoute else {
            log.debug("The sound goes to the \(public: route.logName) already")
            return
        }
        guard begin(.speaker) else { return }
        defer { finish(.speaker) }
        log.info("Moving the sound of call \(redacted: shown.id) to the \(public: route.logName)")
        do {
            try await service.selectAudioRoute(route)
        } catch {
            fail(.audioRoute, error, call: shown.id)
            return
        }
        guard isLive(shown.id, after: "moving the sound") else { return }
        moveAudio(to: route)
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
        guard begin(.flipCamera) else { return }
        defer { finish(.flipCamera) }
        let position = cameraPosition.flipped
        log.info("Switching to the \(public: position.logName) camera in call \(redacted: shown.id)")
        do {
            try await service.selectCamera(position)
        } catch {
            fail(.flipCamera, error, call: shown.id)
            return
        }
        guard isLive(shown.id, after: "switching cameras") else { return }
        cameraPosition = position
    }

    // MARK: People

    /// Asks the person with `handle` to join the call the screen shows. They show at once, not yet joined, and join as
    /// the app reports them joining.
    ///
    /// Refused unless the control policy offers adding someone now: the call is through, with room for one more.
    /// Adding someone on the call already does nothing.
    public func addParticipant(_ handle: CallHandle) async {
        guard let shown = allowedShownCall(for: .addParticipant, operation: .addParticipant) else { return }
        guard !participants.contains(where: { $0.id == handle }) else {
            log.warning("\(redacted: handle.value) is on call \(redacted: shown.id) already")
            return
        }
        log.info("Adding \(redacted: handle.value) to call \(redacted: shown.id)")
        // They show at once, asked, and take their place in the count, so a second tap can't overfill the call.
        addedParticipants[shown.id, default: []].append(handle)
        refresh()
        do {
            try await service.addParticipant(handle, to: shown)
        } catch {
            guard isLive(shown.id, after: "adding someone") else { return }
            addedParticipants[shown.id]?.removeAll { $0 == handle }
            refresh()
            fail(.addParticipant, error, call: shown.id)
            return
        }
        guard isLive(shown.id, after: "adding someone") else { return }
        log.debug("Asked \(redacted: handle.value) to join call \(redacted: shown.id)")
    }

    // MARK: The screen

    /// Minimizes the call screen to a bar, or a video call that's through to a floating tile, so the person can use the
    /// rest of the app. A call ringing here can't be minimized.
    public func minimize() {
        guard presentation == .fullScreen, call?.state != .incomingRinging else {
            log.debug("Nothing to minimize: the call shows as \(public: presentation.logName)")
            return
        }
        isMinimized = true
        log.info("Minimized the call screen")
        refresh()
        if ending != nil {
            scheduleEndClosing()
        }
    }

    /// Brings back the full call screen from its bar or tile.
    public func restore() {
        guard isMinimized else {
            log.debug("The call screen isn't minimized")
            return
        }
        isMinimized = false
        log.info("Returned to the call screen")
        refresh()
        if ending != nil {
            scheduleEndClosing()
        }
    }

    /// Closes the end of a call that shows.
    public func close() {
        guard let closed = ending else {
            log.debug("No call's end shows to close")
            return
        }
        ending = nil
        tasks.cancel(.closingEnd)
        isMinimized = false
        log.info("Closed the end of call \(redacted: closed.call.id)")
        refresh()
    }

    /// Calls the person again from the end of a call that shows, as a video call if it was one.
    public func callAgain() async {
        guard let ended = ending?.call else {
            log.warning("No call's end shows to call again from")
            return
        }
        log.info("Calling again after call \(redacted: ended.id)")
        close()
        await startCall(to: ended.handle, hasVideo: ended.hasVideo && controlPolicy.allowsVideo)
    }

    /// Clears the latest ``failure``, once the screen has told the person.
    public func dismissFailure() {
        guard failure != nil else { return }
        failure = nil
        log.debug("The failure was dismissed")
    }

    // MARK: Helpers

    /// The center's call ringing here, if one does.
    var callRingingHere: Call? {
        center.calls.first { $0.state == .incomingRinging }
    }

    /// The center's copy of the call the screen shows, while it's live.
    var liveShownCall: Call? {
        call.flatMap { center.call($0.id) }
    }

    /// The route the sound goes to off the speaker: where it went before, if that's still there; else a device the
    /// person connected, else the earpiece.
    var routeOffSpeaker: AudioRoute? {
        if let routeBeforeSpeaker, routeBeforeSpeaker != .speaker, availableAudioRoutes.contains(routeBeforeSpeaker) {
            return routeBeforeSpeaker
        }
        let preferred: [AudioRoute] = [.bluetooth, .car, .headphones, .receiver]
        return preferred.first(where: availableAudioRoutes.contains)
    }

    /// Notes that the sound goes to `route`, and where it went before, if it moves onto the speaker.
    func moveAudio(to route: AudioRoute) {
        if route == .speaker, audioRoute != .speaker {
            routeBeforeSpeaker = audioRoute
        }
        audioRoute = route
    }

    /// The live call the screen shows, if the control policy offers `control` for it now; otherwise nil, having said
    /// why.
    func allowedShownCall(for control: CallControl, operation: CallScreenFailure.Operation) -> Call? {
        guard let shown = liveShownCall else {
            log.warning("No call to \(public: operation.logName)")
            return nil
        }
        guard controlPolicy.allows(control, in: context(of: shown)) else {
            refuse(operation, .notAllowed(control))
            return nil
        }
        return shown
    }

    /// Turns the camera on or off in `call` through the app's media, and returns whether it did, for a call that's
    /// still live when it's done. A request while another is under way does nothing, and returns false.
    @discardableResult
    func turnCamera(on isOn: Bool, in call: Call) async -> Bool {
        guard begin(.camera) else { return false }
        defer { finish(.camera) }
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

    /// Marks `control`'s action as under way, unless one already is: then it says so and returns false.
    func begin(_ control: CallControl) -> Bool {
        guard controlsInFlight.insert(control).inserted else {
            log.debug("The \(public: control.logName) control's last action is still under way: this one is ignored")
            return false
        }
        return true
    }

    /// Marks `control`'s action as done.
    func finish(_ control: CallControl) {
        controlsInFlight.remove(control)
    }

    /// Whether call `id` is still live once an action's wait on the app's media is over; if not, the action's result
    /// is dropped, as the screen already shows how the call ended.
    func isLive(_ id: UUID, after action: String) -> Bool {
        guard center.call(id) == nil else { return true }
        log.debug("Call \(redacted: id) ended while \(public: action): what it did is dropped")
        return false
    }

    /// Turns down what the person asked, for the screen to tell them.
    func refuse(_ operation: CallScreenFailure.Operation, _ error: CallScreenError) {
        failure = CallScreenFailure(operation: operation, error: error)
        log.warning("Didn't \(public: operation.logName): \(error)")
    }

    /// Notes an action that failed: one too late for its call does nothing more, as the screen shows how the call
    /// ended; any other leaves a failure for the screen to tell.
    func fail(_ operation: CallScreenFailure.Operation, _ error: any Error, call id: UUID? = nil) {
        if let error = error as? CallError, Self.isTooLate(error) {
            if let id {
                log.warning("Couldn't \(public: operation.logName) for call \(redacted: id), which is over: \(error)")
            } else {
                log.warning("Couldn't \(public: operation.logName): the call is over: \(error)")
            }
            return
        }
        failure = CallScreenFailure(operation: operation, error: error)
        if let id {
            log.error("Couldn't \(public: operation.logName) for call \(redacted: id): \(error)")
        } else {
            log.error("Couldn't \(public: operation.logName): \(error)")
        }
    }

    /// Whether `error` says the call had already ended, or moved on, when the action reached it.
    static func isTooLate(_ error: CallError) -> Bool {
        switch error {
        case .callNotFound, .callEnded, .invalidTransition: true
        default: false
        }
    }
}
