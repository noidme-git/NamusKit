import NamusKitContacts
import NamusKitIdentity

// MARK: Requests

extension ContactListModel {
    /// Accepts the request `id`'s person sent: they become a contact, and the acceptance goes to the app's delivery.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request from them waits any more;
    ///   ``ContactsUIError/deliveryFailed`` if the acceptance couldn't be handed over, when they're a contact all the
    ///   same and get it when they ask again; ``ContactsUIError/storageFailed`` if the store couldn't save.
    public func acceptRequest(from id: Fingerprint) async throws(ContactsUIError) {
        try await actions.acceptRequest(from: id) { await refresh() }
    }

    /// Declines the request `id`'s person sent. They aren't told; a new request from them waits again. To hear from
    /// them no more, ``block(_:)`` them.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request from them waits any more;
    ///   ``ContactsUIError/storageFailed`` if the store couldn't save.
    public func declineRequest(from id: Fingerprint) async throws(ContactsUIError) {
        try await actions.declineRequest(from: id) { await refresh() }
    }

    /// Takes back the request the person sent `id`'s person.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request to them waits any more; ``ContactsUIError/storageFailed``
    ///   if the store couldn't save.
    public func cancelRequest(to id: Fingerprint) async throws(ContactsUIError) {
        try await actions.cancelRequest(to: id) { await refresh() }
    }

    /// Sends the request the person sent `id`'s person again, for when it may not have arrived: the same request, as
    /// the store holds it now, handed to the app's delivery again. If they asked meanwhile, this accepts them instead.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if no request to them waits any more; ``ContactsUIError/deliveryFailed``
    ///   if the request couldn't be handed over; ``ContactsUIError/storageFailed`` if the store couldn't be read or
    ///   save.
    public func resendRequest(to id: Fingerprint) async throws(ContactsUIError) {
        try await actions.resendRequest(to: id) { await refresh() }
    }
}

// MARK: People

extension ContactListModel {
    /// Blocks `id`'s person in the app's block list: their requests and acceptances are ignored from now on, and
    /// pending requests with them end. A contact the person blocks stays a contact; ``remove(_:)`` them too to have
    /// them gone.
    ///
    /// - Throws: ``ContactsUIError/ownIdentity`` for the person themselves; ``ContactsUIError/blockListFull`` if the
    ///   block list holds as many as the app allows.
    public func block(_ id: Fingerprint) async throws(ContactsUIError) {
        try await actions.block(id) { await showBlocks() }
    }

    /// Unblocks `id`'s person in the app's block list. Unblocking someone who isn't blocked does nothing.
    public func unblock(_ id: Fingerprint) async {
        await actions.unblock(id) { await showBlocks() }
    }

    /// Removes the contact `id`, and takes back a request the person sent them. They aren't told.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if they aren't a contact; ``ContactsUIError/storageFailed`` if the store
    ///   couldn't be read or save.
    public func remove(_ id: Fingerprint) async throws(ContactsUIError) {
        try await actions.remove(id) { await refresh() }
    }
}
