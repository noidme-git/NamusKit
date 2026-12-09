import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

// MARK: Verifying and naming

extension ContactProfileModel {
    /// Marks the contact verified: the person compared safety numbers with them, or checked their keys another way.
    /// It clears ``hasNewKeys``: the keys checked are the new ones.
    ///
    /// - Throws: ``PeopleError/notFound`` if they aren't a contact; ``PeopleError/storageFailed`` if the store
    ///   couldn't save.
    public func markVerified() async throws(PeopleError) {
        try await change(.markVerified) { $0.isVerified = true }
        hasNewKeys = false
        log.info("Marked \(redacted: id) verified")
    }

    /// Marks the contact not verified, as when the person isn't sure the keys they checked are theirs.
    ///
    /// - Throws: ``PeopleError/notFound`` if they aren't a contact; ``PeopleError/storageFailed`` if the store
    ///   couldn't save.
    public func markUnverified() async throws(PeopleError) {
        try await change(.markUnverified) { $0.isVerified = false }
        log.info("Marked \(redacted: id) not verified")
    }

    /// Gives the contact a nickname, shown instead of the name they gave, on this device only; nil, or text with
    /// nothing visible in it, takes it away. It's cleaned like every name NamusKitContacts keeps.
    ///
    /// - Throws: ``PeopleError/notFound`` if they aren't a contact; ``PeopleError/storageFailed`` if the store
    ///   couldn't save.
    public func setNickname(_ nickname: String?) async throws(PeopleError) {
        try await change(.setNickname) { $0.nickname = nickname }
        log.info("Changed the nickname of \(redacted: id); it has one: \(self.nickname != nil)")
    }

    /// Changes the contact in the store, then shows the change.
    private func change(
        _ action: PersonAction,
        _ change: @escaping @Sendable (inout Contact) -> Void
    ) async throws(PeopleError) {
        do {
            try await contacts.update(id, change)
        } catch {
            throw log.failure(of: action, on: id, error)
        }
        await refresh()
    }
}

// MARK: Blocking and removing

extension ContactProfileModel {
    /// Blocks the person: their requests and acceptances are ignored from now on, and pending requests with them end.
    /// A contact stays a contact; ``remove()`` them too to have them gone.
    ///
    /// - Throws: ``PeopleError/blockListFull`` if the store blocks as many as it can; ``PeopleError/ownIdentity`` for
    ///   the person themselves; ``PeopleError/storageFailed`` if the store couldn't save.
    public func block() async throws(PeopleError) {
        do {
            try await contacts.block(id)
        } catch {
            throw log.failure(of: .block, on: id, error)
        }
        log.info("Blocked \(redacted: id)")
        await refresh()
    }

    /// Unblocks the person. Unblocking someone who isn't blocked does nothing.
    ///
    /// - Throws: ``PeopleError/storageFailed`` if the store couldn't save.
    public func unblock() async throws(PeopleError) {
        do {
            try await contacts.unblock(id)
        } catch {
            throw log.failure(of: .unblock, on: id, error)
        }
        log.info("Unblocked \(redacted: id)")
        await refresh()
    }

    /// Removes the contact, and takes back a request the person sent them. They aren't told.
    ///
    /// - Throws: ``PeopleError/notFound`` if they aren't a contact; ``PeopleError/storageFailed`` if the store
    ///   couldn't save.
    public func remove() async throws(PeopleError) {
        let isContact: Bool
        do {
            isContact = try await contacts.load(id) != nil
        } catch {
            throw log.failure(of: .remove, on: id, error)
        }
        guard isContact else {
            log.warning("Couldn't \(public: PersonAction.remove.rawValue) \(redacted: id): not a contact")
            throw .notFound
        }
        do {
            try await contacts.remove(id)
        } catch {
            throw log.failure(of: .remove, on: id, error)
        }
        log.info("Removed the contact \(redacted: id)")
        await refresh()
    }
}

// MARK: Muting

extension ContactProfileModel {
    /// Mutes the person for `duration`, or until they're unmuted when it's nil, replacing any mute they had.
    ///
    /// - Throws: ``PeopleError/storageFailed`` if the app's mutes couldn't be saved.
    public func mute(for duration: Duration?) async throws(PeopleError) {
        let end = duration.map { now().addingTimeInterval(max($0, .zero).timeInterval) } ?? .distantFuture
        do {
            try await mutes.mute(id, until: end)
        } catch {
            throw log.failure(of: .mute, on: id, error)
        }
        setMuteEnd(end)
        if let duration {
            log.info("Muted \(redacted: id) for \(duration)")
        } else {
            log.info("Muted \(redacted: id) until unmuted")
        }
    }

    /// Unmutes the person. Unmuting someone who isn't muted does nothing.
    ///
    /// - Throws: ``PeopleError/storageFailed`` if the app's mutes couldn't be saved.
    public func unmute() async throws(PeopleError) {
        do {
            try await mutes.unmute(id)
        } catch {
            throw log.failure(of: .unmute, on: id, error)
        }
        setMuteEnd(nil)
        log.info("Unmuted \(redacted: id)")
    }
}

// MARK: Sharing

extension ContactProfileModel {
    /// The card that passes the contact on: their public identity and their own profile, never the nickname or the
    /// verification, for the app to send or show as it likes.
    ///
    /// - Throws: ``PeopleError/notFound`` if they aren't a contact; ``PeopleError/notShareable`` if their keys aren't
    ///   verified and the app shares only verified contacts (see ``canShare``).
    public func share() throws(PeopleError) -> ContactCard {
        guard let contact else {
            log.warning("Couldn't \(public: PersonAction.share.rawValue) \(redacted: id): not a contact")
            throw .notFound
        }
        guard contact.isVerified || sharesUnverifiedContacts else {
            log.warning("Couldn't \(public: PersonAction.share.rawValue) \(redacted: id): their keys aren't verified")
            throw .notShareable
        }
        log.info("Shared the contact \(redacted: id), verified: \(contact.isVerified)")
        return ContactCard(contact)
    }
}
