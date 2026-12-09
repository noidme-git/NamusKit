import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

/// What the people screens do to one person in the store, with one rule for each whichever screen asks: answering and
/// taking back requests, asking again, blocking, unblocking and removing.
///
/// Each action changes the store and writes what it did under the category of the model that owns it. Then it lets
/// the model `show` the change, and only then hands any request or acceptance it made to the app's delivery, so the
/// screen is current as the action returns, even when the delivery fails.
@MainActor
struct PersonActions {
    let contacts: ContactStore
    let handoff: MessageHandoff
    let log: Log

    /// Creates the actions of a model whose log is `log`, already under the model's category.
    init(contacts: ContactStore, delivery: any ContactMessageDelivery, log: Log) {
        self.contacts = contacts
        handoff = MessageHandoff(delivery: delivery, log: log)
        self.log = log
    }

    // MARK: Requests

    /// Accepts the request `id`'s person sent, shows it, and hands the acceptance over.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request from them waits; ``ContactsUIError/deliveryFailed`` if the
    ///   acceptance couldn't be handed over, when they're a contact all the same; ``ContactsUIError/storageFailed`` if
    ///   the store couldn't save.
    func acceptRequest(from id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
        let reply: ContactMessage
        do {
            reply = try await contacts.acceptRequest(from: id).reply
        } catch {
            throw log.failure(of: .acceptRequest, on: id, error)
        }
        log.info("Accepted the request from \(redacted: id)")
        await show()
        try await handoff.deliver(reply, after: .acceptRequest)
    }

    /// Declines the request `id`'s person sent, and shows it. They aren't told.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request from them waits; ``ContactsUIError/storageFailed`` if the
    ///   store couldn't save.
    func declineRequest(from id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
        do {
            try await contacts.declineRequest(from: id)
        } catch {
            throw log.failure(of: .declineRequest, on: id, error)
        }
        log.info("Declined the request from \(redacted: id)")
        await show()
    }

    /// Takes back the request the person sent `id`'s person, and shows it.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request to them waits; ``ContactsUIError/storageFailed`` if the
    ///   store couldn't save.
    func cancelRequest(to id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
        do {
            try await contacts.cancelRequest(to: id)
        } catch {
            throw log.failure(of: .cancelRequest, on: id, error)
        }
        log.info("Took back the request to \(redacted: id)")
        await show()
    }

    /// Makes the request the person sent `id`'s person again, as the store holds it now, shows it, and hands it over.
    /// If they asked meanwhile, the store accepts them instead.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request to them waits; ``ContactsUIError/deliveryFailed`` if the
    ///   request couldn't be handed over; ``ContactsUIError/storageFailed`` if the store couldn't be read or save.
    func resendRequest(to id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
        let waiting: ContactRequest?
        do {
            waiting = try await contacts.snapshot().requests.first { $0.id == id && $0.direction == .outgoing }
        } catch {
            throw log.failure(of: .resendRequest, on: id, error)
        }
        guard let waiting else {
            log.warning("Couldn't \(public: PersonAction.resendRequest.rawValue) \(redacted: id): no request waits")
            throw .notFound
        }
        let message: ContactMessage
        do {
            message = try await contacts.makeRequest(to: waiting.publicIdentity, knownProfile: waiting.profile)
        } catch {
            throw log.failure(of: .resendRequest, on: id, error)
        }
        log.info("Asked \(redacted: id) again")
        await show()
        try await handoff.deliver(message, after: .resendRequest)
    }

    // MARK: People

    /// Blocks `id`'s person, and shows it.
    ///
    /// - Throws: ``ContactsUIError/blockListFull`` if the store blocks as many as it can;
    ///   ``ContactsUIError/ownIdentity`` for the person themselves; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't save.
    func block(_ id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
        do {
            try await contacts.block(id)
        } catch {
            throw log.failure(of: .block, on: id, error)
        }
        log.info("Blocked \(redacted: id)")
        await show()
    }

    /// Unblocks `id`'s person, and shows it. Unblocking someone who isn't blocked does nothing.
    ///
    /// - Throws: ``ContactsUIError/storageFailed`` if the store couldn't save.
    func unblock(_ id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
        do {
            try await contacts.unblock(id)
        } catch {
            throw log.failure(of: .unblock, on: id, error)
        }
        log.info("Unblocked \(redacted: id)")
        await show()
    }

    /// Removes the contact `id`, with a request the person sent them, and shows it.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't be read or save.
    func remove(_ id: Fingerprint, then show: () async -> Void) async throws(ContactsUIError) {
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
        await show()
    }
}
