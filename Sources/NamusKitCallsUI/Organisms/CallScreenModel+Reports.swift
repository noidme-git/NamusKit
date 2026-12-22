import Foundation
import NamusKitCalls
import NamusKitCore

extension CallScreenModel {
    // MARK: What the app hears

    /// The other side says this device's call `id` rings there: its status goes from "Calling…" to "Ringing…".
    ///
    /// A report about a call that isn't ringing at the other end, or isn't live, changes nothing.
    public func reportRinging(_ id: UUID) {
        guard center.call(id)?.state == .outgoingRinging else {
            log.debug("Call \(redacted: id) isn't ringing out: its ringing there changes nothing")
            return
        }
        guard ringingRemotely.insert(id).inserted else { return }
        log.debug("Call \(redacted: id) rings at the other end")
        refresh()
    }

    /// Follows where the app's media says the call's sound plays, until the model stops.
    func followAudioOutputs() async {
        let outputs = await service.audioOutputs()
        guard isFollowing else {
            log.debug("Stopped while the media service was asked where the sound plays")
            return
        }
        tasks.follow(.audioOutputs, outputs, log: log) { [weak self] outputs in
            self?.apply(outputs)
        }
    }

    /// Takes where the app's media says the call's sound plays now, and where it can go: such as when the person
    /// connects headphones, or the system moves the sound.
    func apply(_ outputs: AudioOutputs) {
        guard outputs.current != audioOutput || outputs.available != availableAudioOutputs else { return }
        moveAudio(to: outputs.current)
        availableAudioOutputs = outputs.available
        log.debug("The sound goes to the \(public: outputs.current.logName), of \(outputs.available.count) outputs")
        refresh()
    }

    /// The camera turned on or off in call `id` other than by the person's choice here, such as when the system took
    /// it away, or the app turned it on as the call started.
    ///
    /// A report about a call that isn't live changes nothing.
    public func reportCameraOn(_ isOn: Bool, for id: UUID) {
        guard center.call(id) != nil else {
            let change = isOn ? "on" : "off"
            log.debug("Call \(redacted: id) isn't live: its camera turning \(public: change) changes nothing")
            return
        }
        let newCameraCallID = isOn ? id : (cameraCallID == id ? nil : cameraCallID)
        guard newCameraCallID != cameraCallID else { return }
        cameraCallID = newCameraCallID
        log.debug("The camera turned \(public: isOn ? "on" : "off") in call \(redacted: id)")
        refresh()
    }

    /// A reading of call `id`'s connection, as a quality: the screen shows it once it settles, by the
    /// ``ConnectionQualityPolicy``.
    ///
    /// A reading about a call that isn't live changes nothing.
    public func reportConnectionQuality(_ quality: ConnectionQuality, for id: UUID) {
        guard center.call(id) != nil else {
            log.debug("Call \(redacted: id) isn't live: its connection's reading changes nothing")
            return
        }
        var settling = qualities[id] ?? QualitySettling()
        let previous = settling.shown
        let changed = settling.add(quality, readingsToSettle: qualityPolicy.readingsToSettle)
        qualities[id] = settling
        guard changed, let shown = settling.shown else { return }
        if shown.isWeak {
            log.warning("The connection of call \(redacted: id) is weak")
        } else if previous?.isWeak == true {
            log.notice("The connection of call \(redacted: id) is back: \(public: shown.logName)")
        } else {
            log.debug("The connection of call \(redacted: id) is \(public: shown.logName)")
        }
        refresh()
    }

    /// A measurement of call `id`'s connection: the ``ConnectionQualityPolicy`` reads its quality, which the screen
    /// shows once it settles.
    ///
    /// - Parameters:
    ///   - roundTrip: The time a packet took there and back; nil when it wasn't measured.
    ///   - packetLoss: The share of packets lost, from 0 to 1; nil when it wasn't measured.
    ///   - id: The call.
    public func reportConnection(roundTrip: Duration?, packetLoss: Double?, for id: UUID) {
        guard let quality = qualityPolicy.quality(roundTrip: roundTrip, packetLoss: packetLoss) else {
            log.debug("A reading of call \(redacted: id)'s connection measured nothing")
            return
        }
        reportConnectionQuality(quality, for: id)
    }

    /// Something that happened to someone on call `id`: they joined or left, muted, turned their video on or off, or
    /// started or stopped speaking.
    ///
    /// Someone who joins without being added here, as when another person on the call added them, joins the list.
    /// The person the call is with doesn't leave it: the call's end says so. A report about a call that isn't live, or
    /// about someone who isn't on it, changes nothing.
    public func reportParticipant(_ change: CallParticipant.Change, for handle: CallHandle, in id: UUID) {
        guard let live = center.call(id) else {
            log.debug("Call \(redacted: id) isn't live: \(public: change.logName) changes nothing")
            return
        }
        let isOnCall = handle == live.handle || addedParticipants[id]?.contains(handle) == true
        switch change {
        case .joined where !isOnCall:
            addedParticipants[id, default: []].append(handle)
            log.debug("\(redacted: handle.value) joined call \(redacted: id) without being added here")
        case .left:
            participantLeft(handle, call: live)
            return
        case .muted, .video, .speaking:
            guard isOnCall else {
                log.debug("\(redacted: handle.value) isn't on call \(redacted: id): \(public: change.logName) ignored")
                return
            }
        case .joined:
            break
        }
        let before = participantMedia[id]?[handle]
        var media = before ?? ParticipantMedia()
        media.apply(change)
        guard before != media else { return }
        participantMedia[id, default: [:]][handle] = media
        log.debug("\(redacted: handle.value) in call \(redacted: id): \(public: change.logName)")
        refresh()
    }

    /// Someone added to `call` left it; the person it's with doesn't leave it, as its end says so.
    private func participantLeft(_ handle: CallHandle, call: Call) {
        guard handle != call.handle else {
            log.debug("The person call \(redacted: call.id) is with doesn't leave it: its end says so")
            return
        }
        guard addedParticipants[call.id]?.contains(handle) == true else {
            log.debug("\(redacted: handle.value) isn't on call \(redacted: call.id): their leaving changes nothing")
            return
        }
        addedParticipants[call.id]?.removeAll { $0 == handle }
        participantMedia[call.id]?[handle] = nil
        log.debug("\(redacted: handle.value) left call \(redacted: call.id)")
        refresh()
    }
}
