import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

// MARK: Requests

extension ContactProfileModel {
    /// Accepts the request the person sent: they become a contact, and the acceptance goes to the app's delivery.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request from them waits any more;
    ///   ``ContactsUIError/deliveryFailed`` if the acceptance couldn't be handed over, when they're a contact all the
    ///   same and get it when they ask again; ``ContactsUIError/storageFailed`` if the store couldn't save.
    public func acceptRequest() async throws(ContactsUIError) {
        try await actions.acceptRequest(from: id) { await refresh() }
    }

    /// Declines the request the person sent. They aren't told; a new request from them waits again.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request from them waits any more;
    ///   ``ContactsUIError/storageFailed`` if the store couldn't save.
    public func declineRequest() async throws(ContactsUIError) {
        try await actions.declineRequest(from: id) { await refresh() }
    }

    /// Takes back the request the person viewing sent them.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request to them waits any more; ``ContactsUIError/storageFailed``
    ///   if the store couldn't save.
    public func cancelRequest() async throws(ContactsUIError) {
        try await actions.cancelRequest(to: id) { await refresh() }
    }

    /// Sends the request the person viewing sent them again, for when it may not have arrived. If they asked
    /// meanwhile, this accepts them instead.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request to them waits any more; ``ContactsUIError/deliveryFailed``
    ///   if the request couldn't be handed over; ``ContactsUIError/storageFailed`` if the store couldn't be read or
    ///   save.
    public func resendRequest() async throws(ContactsUIError) {
        try await actions.resendRequest(to: id) { await refresh() }
    }
}

// MARK: Verifying and naming

extension ContactProfileModel {
    /// Marks the contact verified: the person compared safety numbers with them, or checked their keys another way.
    /// A warning that their keys changed goes: the keys checked are the new ones.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't save.
    public func markVerified() async throws(ContactsUIError) {
        try await change(.markVerified) { $0.isVerified = true }
        log.info("Marked \(redacted: id) verified")
    }

    /// Marks the contact not verified, as when the person isn't sure the keys they checked are theirs.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't save.
    public func markUnverified() async throws(ContactsUIError) {
        try await change(.markUnverified) { $0.isVerified = false }
        log.info("Marked \(redacted: id) not verified")
    }

    /// Gives the contact a nickname, shown instead of the name they gave, on this device only; nil, or text with
    /// nothing visible in it, takes it away. It's cleaned like every name NamusKitContacts keeps.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't save.
    public func setNickname(_ nickname: String?) async throws(ContactsUIError) {
        try await change(.setNickname) { $0.nickname = nickname }
        log.info("Changed the nickname of \(redacted: id); it has one: \(self.nickname != nil)")
    }

    /// Changes the contact in the store, then shows the change.
    private func change(
        _ action: PersonAction,
        _ change: @escaping @Sendable (inout Contact) -> Void
    ) async throws(ContactsUIError) {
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
    /// - Throws: ``ContactsUIError/blockListFull`` if the store blocks as many as it can;
    ///   ``ContactsUIError/ownIdentity`` for the person themselves; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't save.
    public func block() async throws(ContactsUIError) {
        try await actions.block(id) { await refresh() }
    }

    /// Unblocks the person. Unblocking someone who isn't blocked does nothing.
    ///
    /// - Throws: ``ContactsUIError/storageFailed`` if the store couldn't save.
    public func unblock() async throws(ContactsUIError) {
        try await actions.unblock(id) { await refresh() }
    }

    /// Removes the contact, and takes back a request the person sent them. They aren't told.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't be read or save.
    public func remove() async throws(ContactsUIError) {
        try await actions.remove(id) { await refresh() }
    }
}

// MARK: Sharing

extension ContactProfileModel {
    /// The card that passes the contact on: their public identity and their own profile, never the nickname or the
    /// verification, for the app to send as its ``ContactCard/rawRepresentation`` or show as it likes.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/notShareable`` if their keys
    ///   aren't verified and the ``policy`` shares only verified contacts (see ``canShare``).
    public func share() throws(ContactsUIError) -> ContactCard {
        guard let contact else {
            log.warning("Couldn't \(public: PersonAction.share.rawValue) \(redacted: id): not a contact")
            throw .notFound
        }
        guard contact.isVerified || policy.sharesUnverifiedContacts else {
            log.warning("Couldn't \(public: PersonAction.share.rawValue) \(redacted: id): their keys aren't verified")
            throw .notShareable
        }
        log.info("Shared the contact \(redacted: id), verified: \(contact.isVerified)")
        return ContactCard(contact)
    }
}
