import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitNotifications

// MARK: Muting

extension ContactProfileModel {
    /// Mutes the person for `length`, replacing any mute they had: until they're unmuted by default. The mute is in
    /// the app's `MuteList`, so it covers every notification about them, whatever its conversation. A length of no
    /// time, or less, unmutes them.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps no mutes; ``ContactsUIError/storageFailed`` if
    ///   the mute couldn't be saved.
    public func mute(for length: MuteLength = .always) async throws(ContactsUIError) {
        let mutes = try availableMutes(for: .mute)
        let person = PersonID(id)
        let end: Date?
        do {
            end = try await Self.withList(mutes) { list in
                try list.mute(person, for: length)
                return list.muteEnd(for: person)
            }
        } catch {
            throw log.failure(of: .mute, on: id, error)
        }
        setMuteEnd(end)
        switch length.duration {
        case nil:
            log.info("Muted \(redacted: id) until unmuted")
        case let duration? where duration > .zero:
            log.info("Muted \(redacted: id) for \(duration)")
        case .some:
            log.info("Unmuted \(redacted: id) in place of muting them for no time")
        }
    }

    /// Unmutes the person. Unmuting someone who isn't muted does nothing.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps no mutes; ``ContactsUIError/storageFailed`` if
    ///   the mute couldn't be removed.
    public func unmute() async throws(ContactsUIError) {
        let mutes = try availableMutes(for: .unmute)
        let person = PersonID(id)
        do {
            try await Self.withList(mutes) { list in try list.unmute(person) }
        } catch {
            throw log.failure(of: .unmute, on: id, error)
        }
        setMuteEnd(nil)
        log.info("Unmuted \(redacted: id)")
    }

    /// The app's mutes, for `action`.
    ///
    /// - Throws: ``ContactsUIError/mutingUnavailable`` if the app keeps none.
    private func availableMutes(for action: PersonAction) throws(ContactsUIError) -> MuteList {
        guard let mutes else {
            log.warning("Couldn't \(public: action.rawValue) \(redacted: id): the app keeps no mutes")
            throw .mutingUnavailable
        }
        return mutes
    }

    /// Runs `work` on the app's mute list away from the main actor, as the list reads and writes its files.
    @concurrent
    nonisolated static func withList<Value: Sendable>(
        _ mutes: MuteList,
        _ work: @Sendable (MuteList) throws -> Value
    ) async rethrows -> Value {
        try work(mutes)
    }
}

// MARK: Following the mute

extension ContactProfileModel {
    /// Reads the mute on the person, when the app keeps mutes. One the list can't read, such as while the device is
    /// locked, counts as none, as it does for the notifications about them.
    func loadMute() async {
        guard let mutes else {
            log.debug("Read no mute on \(redacted: id): the app keeps none")
            return
        }
        let person = PersonID(id)
        let end = await Self.withList(mutes) { list in list.muteEnd(for: person) }
        setMuteEnd(end)
        log.debug("Read the mute on \(redacted: id): muted: \(end != nil)")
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
