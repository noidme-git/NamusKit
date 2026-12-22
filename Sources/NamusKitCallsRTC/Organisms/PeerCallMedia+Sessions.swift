import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitRTC

// A call media's sessions: made and followed, with what they signal and report handed to the readers.
extension PeerCallMedia {
    // MARK: Sessions

    func live(_ callID: UUID) throws(RTCError) -> PeerSession {
        guard let session = sessions[callID] else {
            log.warning("Call \(redacted: callID) has no session")
            throw .sessionNotFound
        }
        return session
    }

    func makeSession(_ callID: UUID, role: PeerSession.Role, hasVideo: Bool) -> PeerSession {
        let session = PeerSession(
            engine: engine,
            role: role,
            policy: policy,
            preferences: preferences,
            recovery: recovery,
            tracks: hasVideo ? [.audio, .video] : [.audio],
            id: callID,
            stopwatch: stopwatch,
            log: sessionLog
        )
        sessions[callID] = session
        if hasVideo {
            videoCalls.insert(callID)
        }
        let signals = Task { [weak self] in
            for await signal in session.signals {
                guard let media = self else { return }
                await media.forward(signal, for: callID)
            }
        }
        let events = Task { [weak self] in
            for await event in session.events {
                guard let media = self else { return }
                await media.forward(event, for: callID)
            }
        }
        forwarding[callID] = [signals, events]
        return session
    }

    func forward(_ signal: PeerSession.Signal, for callID: UUID) {
        guard sessions[callID] != nil else {
            log.debug("Call \(redacted: callID)'s media stopped: its last signal is dropped")
            return
        }
        switch signal {
        case .description(let description):
            log.debug("Call \(redacted: callID) sends its \(public: description.kind.logName)")
            send(.description(description, callID: callID))
        case .candidate(let candidate):
            log.debug("Call \(redacted: callID) sends a candidate")
            send(.candidate(candidate, callID: callID))
        }
    }

    func forward(_ event: PeerSession.Event, for callID: UUID) {
        switch event {
        case .connectionStateChanged(let state):
            // A stopped call's close is published as it stops.
            guard state != .closed || sessions[callID] != nil else { return }
            publish(.connectionStateChanged(state, callID: callID))
        case .pairSelected(let pair):
            publish(.pairSelected(pair, callID: callID))
        case .dataChannelChanged(let label, let isOpen):
            publish(.dataChannelChanged(label: label, isOpen: isOpen, callID: callID))
        case .dataReceived(let data, let label):
            publish(.dataReceived(data, label: label, callID: callID))
        }
    }

    // MARK: Readers

    /// Hands `signal` to the signalling loop, or keeps it for the next when none reads.
    func send(_ signal: Signal) {
        guard let reader = signalReader else {
            unreadSignals.append(signal)
            return
        }
        if case .terminated = reader.continuation.yield(signal) {
            signalReader = nil
            unreadSignals.append(signal)
        }
    }

    func signalReaderEnded(_ id: UInt64) {
        guard signalReader?.id == id else { return }
        signalReader = nil
        log.debug("The signalling loop stopped: signals wait for the next")
    }

    func publish(_ event: Event) {
        for continuation in eventReaders.values {
            continuation.yield(event)
        }
    }

    func eventReaderEnded(_ id: UInt64) {
        guard eventReaders.removeValue(forKey: id) != nil else { return }
        log.debug("A stream of media events ended: \(eventReaders.count) open")
    }
}
