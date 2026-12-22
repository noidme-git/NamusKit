import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitRTC

// A call media's sessions: made, followed and recovered, with what they signal and report handed to the readers.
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
            queue(.description(description, callID: callID))
        case .candidate(let candidate):
            log.debug("Call \(redacted: callID) sends a candidate")
            queue(.candidate(candidate, callID: callID))
        }
    }

    func forward(_ event: PeerSession.Event, for callID: UUID) {
        switch event {
        case .connectionStateChanged(let state):
            // A stopped call's close is published as it stops.
            guard state != .closed || sessions[callID] != nil else { return }
            follow(state, of: callID)
            publish(.connectionStateChanged(state, callID: callID))
        case .pairSelected(let pair):
            publish(.pairSelected(pair, callID: callID))
        case .dataChannelChanged(let label, let isOpen):
            publish(.dataChannelChanged(label: label, isOpen: isOpen, callID: callID))
        case .dataReceived(let data, let label):
            publish(.dataReceived(data, label: label, callID: callID))
        }
    }

    // MARK: Recovery

    /// Recovers a started caller's call whose connection dropped, until it's back or the call ends; a callee's waits
    /// for the caller's offer.
    func follow(_ state: ConnectionState, of callID: UUID) {
        switch state {
        case .disconnected, .failed:
            guard recoveries[callID] == nil, let session = sessions[callID], session.role == .caller,
                  startedCalls.contains(callID) else { return }
            log.info("Call \(redacted: callID) lost its connection: it recovers")
            recoveries[callID] = Task { [weak self] in
                await self?.recoverUntilCancelled(session)
            }
        case .connected:
            guard let recovering = recoveries.removeValue(forKey: callID) else { return }
            recovering.cancel()
            log.debug("Call \(redacted: callID) is back: it stops recovering")
        case .new, .connecting, .closed:
            // A call whose media stopped stopped its recovery too.
            break
        }
    }

    /// Recovers `session`, then again after the recovery policy's wait each time, until the task is cancelled as the
    /// connection comes back or the call ends.
    func recoverUntilCancelled(_ session: PeerSession) async {
        var attempt = 0
        while !Task.isCancelled {
            attempt += 1
            do {
                try await session.recover()
            } catch {
                log.warning("Call \(redacted: session.id) couldn't recover: \(error)")
            }
            do {
                try await stopwatch.sleep(for: recovery.retryDelay(afterAttempt: attempt))
            } catch {
                return
            }
        }
    }

    // MARK: Readers

    /// Keeps `signal` for the signalling loop, behind the ones it hasn't taken, and wakes the loop if it waits.
    func queue(_ signal: Signal) {
        unreadSignals.append(signal)
        wakeSignalReader()
    }

    /// The oldest signal no loop has taken, for loop `reader`, waiting until one comes; nil once the loop stopped, a
    /// newer one took over or its task is cancelled. Signals are taken only here, so a loop that ends leaves the rest.
    func nextSignal(for reader: UInt64) async -> Signal? {
        while reader == signalReader, !Task.isCancelled {
            if !unreadSignals.isEmpty {
                return unreadSignals.removeFirst()
            }
            await withCheckedContinuation { signalWaits.append($0) }
        }
        return nil
    }

    /// Wakes the loop reading the signals if it waits, to take what came or to find it no longer reads.
    func wakeSignalReader() {
        let waits = signalWaits
        signalWaits = []
        for wait in waits {
            wait.resume()
        }
    }

    func signalReaderEnded(_ id: UInt64) {
        guard signalReader == id else { return }
        signalReader = nil
        wakeSignalReader()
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
