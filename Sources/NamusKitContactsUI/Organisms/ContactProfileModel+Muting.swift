import Foundation
import NamusKitCore
import NamusKitIdentity

// MARK: Muting

extension ContactProfileModel {
    /// Mutes the person for `duration`, replacing any mute they had. A duration of zero or less mutes them until now:
    /// the mute has ended.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps no mutes; ``ContactsUIError/storageFailed`` if
    ///   the app's mutes couldn't be saved.
    public func mute(for duration: Duration) async throws(ContactsUIError) {
        try await mute(until: now().addingTimeInterval(max(duration, .zero).timeInterval))
    }

    /// Mutes the person until `end`, replacing any mute they had: until they're unmuted by default. An end that has
    /// passed mutes them until now: the mute has ended.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps no mutes; ``ContactsUIError/storageFailed`` if
    ///   the app's mutes couldn't be saved.
    public func mute(until end: Date = .distantFuture) async throws(ContactsUIError) {
        let mutes = try availableMutes(for: .mute)
        let date = now()
        let end = max(end, date)
        do {
            try await mutes.mute(id, until: end)
        } catch {
            throw log.failure(of: .mute, on: id, error)
        }
        setMuteEnd(end)
        if end == .distantFuture {
            log.info("Muted \(redacted: id) until unmuted")
        } else {
            log.info("Muted \(redacted: id) for \(Duration.time(until: end, from: date))")
        }
    }

    /// Unmutes the person. Unmuting someone who isn't muted does nothing.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps no mutes; ``ContactsUIError/storageFailed`` if
    ///   the app's mutes couldn't be saved.
    public func unmute() async throws(ContactsUIError) {
        let mutes = try availableMutes(for: .unmute)
        do {
            try await mutes.unmute(id)
        } catch {
            throw log.failure(of: .unmute, on: id, error)
        }
        setMuteEnd(nil)
        log.info("Unmuted \(redacted: id)")
    }

    /// The app's mutes, for `action`.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps none.
    private func availableMutes(for action: PersonAction) throws(ContactsUIError) -> any MuteStore {
        guard let mutes else {
            log.warning("Couldn't \(public: action.rawValue) \(redacted: id): the app keeps no mutes")
            throw .mutingUnavailable
        }
        return mutes
    }
}

// MARK: Following the mute

extension ContactProfileModel {
    /// Reads the mute on the person, when the app keeps mutes.
    func loadMute() async {
        guard let mutes else {
            log.debug("Read no mute on \(redacted: id): the app keeps none")
            return
        }
        do {
            let end = try await mutes.muteEnd(for: id)
            setMuteEnd(end)
            log.debug("Read the mute on \(redacted: id): muted: \(end != nil)")
        } catch {
            log.error("Couldn't read the mute on \(redacted: id): \(error)")
        }
    }

    /// Shows the mute ending at `end`, and waits for it to end while the profile shows.
    func setMuteEnd(_ end: Date?) {
        muteEnd = end
        muteTask?.cancel()
        muteTask = nil
        guard let end, end != .distantFuture, isStarted else { return }
        let delay = max(Duration.time(until: end, from: now()), .zero)
        let run = runID
        muteTask = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            self?.muteEnded(at: end, run: run)
        }
    }

    /// Shows the mute ended, if it's still the one that ended at `end`.
    private func muteEnded(at end: Date, run: Int) {
        guard run == runID, muteEnd == end else { return }
        muteEnd = nil
        log.debug("The mute on \(redacted: id) ended")
    }
}
