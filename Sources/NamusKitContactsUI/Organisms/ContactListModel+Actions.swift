import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

// MARK: Requests

extension ContactListModel {
    /// Accepts the request `id`'s person sent: they become a contact, and the acceptance goes to the app's delivery.
    ///
    /// - Throws: ``PeopleError/notFound`` if no request from them waits any more; ``PeopleError/deliveryFailed`` if
    ///   the acceptance couldn't be handed over, when they're a contact all the same; ``PeopleError/storageFailed``
    ///   if the store couldn't save.
    public func accept(_ id: Fingerprint) async throws(PeopleError) {
        let reply: ContactMessage
        do {
            reply = try await contacts.acceptRequest(from: id).reply
        } catch {
            throw log.failure(of: .accept, on: id, error)
        }
        log.info("Accepted the request from \(redacted: id)")
        await refresh()
        try await handoff.deliver(reply, after: .accept)
    }

    /// Declines the request `id`'s person sent. They aren't told; a new request from them waits again. To hear from
    /// them no more, ``block(_:)`` them.
    ///
    /// - Throws: ``PeopleError/notFound`` if no request from them waits any more; ``PeopleError/storageFailed`` if
    ///   the store couldn't save.
    public func decline(_ id: Fingerprint) async throws(PeopleError) {
        do {
            try await contacts.declineRequest(from: id)
        } catch {
            throw log.failure(of: .decline, on: id, error)
        }
        log.info("Declined the request from \(redacted: id)")
        await refresh()
    }

    /// Takes back the request the person sent `id`'s person.
    ///
    /// - Throws: ``PeopleError/notFound`` if no request to them waits any more; ``PeopleError/storageFailed`` if the
    ///   store couldn't save.
    public func cancelRequest(to id: Fingerprint) async throws(PeopleError) {
        do {
            try await contacts.cancelRequest(to: id)
        } catch {
            throw log.failure(of: .cancelRequest, on: id, error)
        }
        log.info("Took back the request to \(redacted: id)")
        await refresh()
    }

    /// Sends the request the person sent `id`'s person again, for when it may not have arrived: the same request,
    /// handed to the app's delivery again. If they asked meanwhile, this accepts them instead.
    ///
    /// - Throws: ``PeopleError/notFound`` if no request to them waits any more; ``PeopleError/blocked`` if the person
    ///   blocked them; ``PeopleError/deliveryFailed`` if the request couldn't be handed over;
    ///   ``PeopleError/storageFailed`` if the store couldn't save.
    public func resendRequest(to id: Fingerprint) async throws(PeopleError) {
        guard let request = content.request(with: id, direction: .outgoing) else {
            log.warning("Couldn't \(public: PersonAction.resendRequest.rawValue) \(redacted: id): no request waits")
            throw .notFound
        }
        let message: ContactMessage
        do {
            message = try await contacts.makeRequest(to: request.publicIdentity, knownProfile: request.profile)
        } catch {
            throw log.failure(of: .resendRequest, on: id, error)
        }
        log.info("Asked \(redacted: id) again")
        await refresh()
        try await handoff.deliver(message, after: .resendRequest)
    }
}

// MARK: People

extension ContactListModel {
    /// Blocks `id`'s person: their requests and acceptances are ignored from now on, and pending requests with them
    /// end. A contact the person blocks stays a contact; ``remove(_:)`` them too to have them gone.
    ///
    /// - Throws: ``PeopleError/blockListFull`` if the store blocks as many as it can; ``PeopleError/ownIdentity`` for
    ///   the person themselves; ``PeopleError/storageFailed`` if the store couldn't save.
    public func block(_ id: Fingerprint) async throws(PeopleError) {
        do {
            try await contacts.block(id)
        } catch {
            throw log.failure(of: .block, on: id, error)
        }
        log.info("Blocked \(redacted: id)")
        await refresh()
    }

    /// Unblocks `id`'s person. Unblocking someone who isn't blocked does nothing.
    ///
    /// - Throws: ``PeopleError/storageFailed`` if the store couldn't save.
    public func unblock(_ id: Fingerprint) async throws(PeopleError) {
        do {
            try await contacts.unblock(id)
        } catch {
            throw log.failure(of: .unblock, on: id, error)
        }
        log.info("Unblocked \(redacted: id)")
        await refresh()
    }

    /// Removes the contact `id`, and takes back a request the person sent them. They aren't told. Removing someone
    /// who isn't a contact does nothing.
    ///
    /// - Throws: ``PeopleError/storageFailed`` if the store couldn't save.
    public func remove(_ id: Fingerprint) async throws(PeopleError) {
        do {
            try await contacts.remove(id)
        } catch {
            throw log.failure(of: .remove, on: id, error)
        }
        log.info("Removed the contact \(redacted: id)")
        await refresh()
    }
}
