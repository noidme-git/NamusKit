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

    /// Where the call's sound goes now, and where it can go, as the app's audio session says: such as when the person
    /// connects headphones, or the system moves the sound.
    ///
    /// - Parameters:
    ///   - route: Where the sound goes now. It's among the available routes, whether or not they list it.
    ///   - available: Where it can go, in the order a route menu shows them.
    public func reportAudioRoute(_ route: AudioRoute, available: [AudioRoute]) {
        var routes: [AudioRoute] = []
        for candidate in available + [route] where !routes.contains(candidate) {
            routes.append(candidate)
        }
        guard route != audioRoute || routes != availableAudioRoutes else { return }
        audioRoute = route
        availableAudioRoutes = routes
        log.debug("The sound goes to the \(public: route.logName), of \(routes.count) routes")
        refresh()
    }

    /// The camera turned on or off other than by the person's choice here, such as when the system took it away.
    public func reportCameraOn(_ isOn: Bool) {
        guard isOn != isCameraOn else { return }
        isCameraOn = isOn
        log.debug("The camera turned \(public: isOn ? "on" : "off")")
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
        let isFirst = handle == live.handle
        let isAdded = addedParticipants[id]?.contains(handle) == true
        switch change {
        case .joined:
            if !isFirst, !isAdded {
                addedParticipants[id, default: []].append(handle)
                log.debug("\(redacted: handle.value) joined call \(redacted: id) without being added here")
            }
        case .left:
            guard !isFirst else {
                log.debug("The person call \(redacted: id) is with doesn't leave it: its end says so")
                return
            }
            guard isAdded else {
                log.debug("\(redacted: handle.value) isn't on call \(redacted: id): their leaving changes nothing")
                return
            }
            addedParticipants[id]?.removeAll { $0 == handle }
            participantMedia[id]?[handle] = nil
            log.debug("\(redacted: handle.value) left call \(redacted: id)")
            refresh()
            return
        case .muted, .video, .speaking:
            guard isFirst || isAdded else {
                log.debug("\(redacted: handle.value) isn't on call \(redacted: id): \(public: change.logName) ignored")
                return
            }
        }
        var media = participantMedia[id]?[handle] ?? ParticipantMedia()
        switch change {
        case .joined: media.isJoined = true
        case .left: break
        case .muted(let isMuted): media.isMuted = isMuted
        case .video(let video): media.video = video
        case .speaking(let isSpeaking): media.isSpeaking = isSpeaking
        }
        guard participantMedia[id]?[handle] != media else { return }
        participantMedia[id, default: [:]][handle] = media
        log.debug("\(redacted: handle.value) in call \(redacted: id): \(public: change.logName)")
        refresh()
    }
}
