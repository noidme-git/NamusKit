import Foundation
import NamusKitCore
import NamusKitIdentity

/// Keeps an app's contacts, the requests to become contacts it sent and received, and the identities it blocked; and
/// makes and reads the messages those requests travel in.
///
/// The store never sends anything itself. A request or an acceptance comes back as a ``ContactMessage`` for the app to
/// deliver over any transport, and whatever arrives goes to ``receive(_:)``, which says what it changed. Messages are
/// signed by their sender for one recipient and sealed to that recipient, so only they can open one, and opening it
/// proves who sent it.
///
/// ```swift
/// let contacts = ContactStore(identity: identity, profile: Profile(name: "Ada"), files: files)
/// let request = try await contacts.makeRequest(using: invite, inPerson: true)
/// try await transport.send(request.data, to: request.recipient)
///
/// if case .requestReceived(let request) = try await contacts.receive(data) { show(request) }
/// ```
///
/// Two people become contacts when one accepts the other's request, or when each asks the other. There's at most one
/// pending request with each person: a newer request from someone replaces their older one, the store keeps the newest
/// ``Limits/maximumIncomingRequests`` from others, and a request expires after ``Limits/requestLifetime``. Declining is
/// silent. Every message is applied once: a copy of one already handled, or one sent before the newest message from the
/// same person, changes nothing, so a request you declined doesn't come back, and an old profile doesn't return, when a
/// transport delivers a message again. Messages from someone you blocked are ignored.
///
/// Keep one store per file, in one process. The store reads its file once and keeps the state in memory, so two stores
/// on one file, such as an app's and its extension's over a shared container, would overwrite each other's changes.
/// Have an extension hand the messages it receives to the app, rather than open the store itself.
///
/// Every call is atomic: none suspends while it works, and each saves the whole state before keeping it, so a failed
/// save changes nothing. The state lives in one file of the file store. Every call can throw
/// ``ContactsError/malformedStoredData`` or ``ContactsError/unsupportedVersion`` when that file can't be read, or a
/// newer version wrote it, and the file is never overwritten until ``removeAll()`` clears it; while the file store
/// can't be read or written, as when the device is locked, calls rethrow its error, so the app can try again later.
/// Each method lists only the other errors it throws.
public actor ContactStore {
    /// The file the state lives in, within the file store.
    private let path: String

    let identity: Identity
    private let files: any FileStore
    let limits: Limits
    let now: @Sendable () -> Date
    /// The log, under the "contacts" category.
    let log: Log
    private(set) var profile: Profile

    /// The state as last loaded or saved; nil until it's been read.
    private var cachedState: ContactStoreState?

    /// The continuations of the streams ``updates()`` made.
    private var observers: [UUID: AsyncStream<Snapshot>.Continuation] = [:]

    /// Creates a store.
    ///
    /// - Parameters:
    ///   - identity: Your identity. It signs your requests and acceptances, and opens what's sealed to you.
    ///   - profile: What your requests and acceptances tell people about you. Change it with ``setProfile(_:)``.
    ///   - files: Where the state is kept, such as a `DiskFileStore` with data protection.
    ///   - path: The file the state lives in, within `files`. `"contacts"` by default.
    ///   - limits: How many requests and blocked identities the store keeps, and how long requests last.
    ///   - now: The clock that dates requests, contacts and expirations. The system clock by default, a convenience;
    ///     tests pass their own.
    ///   - log: Where the store notes what it does, under the "contacts" category: contacts saved, changed and
    ///     removed, requests made, answered and received, messages ignored or rejected, identities blocked, and its
    ///     file read, saved or failing. Identities are redacted; names and profiles are never written.
    public init(
        identity: Identity,
        profile: Profile = Profile(),
        files: any FileStore,
        path: String = "contacts",
        limits: Limits = Limits(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(limits.maximumIncomingRequests > 0, "A store must keep at least one incoming request")
        precondition(limits.maximumBlockedIDs >= 0, "A store can't keep a negative number of blocked IDs")
        precondition(limits.requestLifetime > .zero, "Requests must last some time")
        precondition(limits.maximumClockSkew >= .zero, "A clock skew can't be negative")
        self.identity = identity
        self.profile = profile
        self.files = files
        self.path = path
        self.limits = limits
        self.now = now
        var log = log
        log.category = "contacts"
        self.log = log
    }

    deinit {
        observers.values.forEach { $0.finish() }
    }

    // MARK: Your profile

    /// Sets what your requests and acceptances tell people about you from now on, including requests you send again.
    public func setProfile(_ profile: Profile) {
        self.profile = profile
        log.notice("Changed the profile your requests and acceptances carry")
    }

    // MARK: Reading

    /// Your public identity, the public half of the one the store was given: whom requests to you are sealed to.
    public nonisolated var ownIdentity: PublicIdentity {
        identity.publicIdentity
    }

    /// Everything the store holds now.
    public func snapshot() throws -> Snapshot {
        try state().snapshot(limits: limits)
    }

    /// The store's contents now, and again after every change, for as long as the stream is iterated.
    ///
    /// The stream holds only the newest snapshot a slow reader hasn't taken yet. It finishes when the store goes.
    public func updates() throws -> AsyncStream<Snapshot> {
        let snapshot = try state().snapshot(limits: limits)
        let (stream, continuation) = AsyncStream.makeStream(of: Snapshot.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.removeObserver(id) }
        }
        continuation.yield(snapshot)
        log.debug("Started a stream of updates: \(observers.count) open")
        return stream
    }

    /// The contact with `id`, or nil when there's none.
    public func load(_ id: Fingerprint) throws -> Contact? {
        try state().contacts[id]
    }

    /// Whether you blocked `id`.
    public func isBlocked(_ id: Fingerprint) throws -> Bool {
        try state().isBlocked(id)
    }

    // MARK: Contacts

    /// Saves `contact`, adding it or replacing the contact with its ID.
    ///
    /// Use it to add someone without a request, such as from an invite you trust, or to import contacts. To change a
    /// contact, use ``update(_:_:)``, which can't undo a change that arrives meanwhile.
    ///
    /// A pending request with them ends, as they're a contact now, and they aren't told: their request waits no more,
    /// and yours is settled when their acceptance comes. To answer their request, use ``acceptRequest(from:)`` instead,
    /// which tells them.
    ///
    /// - Throws: ``ContactsError/ownIdentity`` for your own identity.
    public func save(_ contact: Contact) throws {
        guard contact.id != identity.fingerprint else {
            log.warning("Didn't save a contact: it's your own identity")
            throw ContactsError.ownIdentity
        }
        var state = try state()
        state.contacts[contact.id] = contact
        state.endRequests(with: contact.id)
        try commit(state)
        log.info("Saved the contact \(redacted: contact.id)")
    }

    /// Changes the contact with `id` and saves it, in one step no other change can come between.
    ///
    /// ```swift
    /// try await contacts.update(contact.id) { $0.nickname = "Mum" }
    /// ```
    ///
    /// - Returns: The contact as changed.
    /// - Throws: ``ContactsError/notFound`` if there's no contact with `id`.
    @discardableResult
    public func update(_ id: Fingerprint, _ change: @Sendable (inout Contact) -> Void) throws -> Contact {
        var state = try state()
        guard var contact = state.contacts[id] else {
            log.warning("Didn't change \(redacted: id): no such contact")
            throw ContactsError.notFound
        }
        change(&contact)
        state.contacts[id] = contact
        try commit(state)
        log.info("Changed the contact \(redacted: id)")
        return contact
    }

    /// Removes the contact with `id`, and takes back a request you sent them. Removing an ID that isn't a contact does
    /// nothing.
    ///
    /// They aren't told. A new request from them later waits for your answer like anyone's; a copy of a message they
    /// sent before changes nothing.
    public func remove(_ id: Fingerprint) throws {
        var state = try state()
        guard state.contacts.removeValue(forKey: id) != nil else {
            log.debug("Removed nothing: \(redacted: id) isn't a contact")
            return
        }
        state.profileDates[id] = nil
        if let waiting = state.pendingRequest(with: id, direction: .outgoing) {
            log.debug("Taking back the request to \(redacted: id) with the contact")
            state.end(waiting)
        }
        try commit(state)
        log.info("Removed the contact \(redacted: id)")
    }

    // MARK: Blocking

    /// Blocks `id`: their requests and acceptances are ignored from now on, and pending requests with them end. A
    /// contact you block stays a contact; remove them too if you want them gone.
    ///
    /// - Throws: ``ContactsError/ownIdentity`` for your own ID, or ``ContactsError/blockListFull`` if the store blocks
    ///   ``Limits/maximumBlockedIDs`` identities already.
    public func block(_ id: Fingerprint) throws {
        guard id != identity.fingerprint else {
            log.warning("Didn't block your own identity")
            throw ContactsError.ownIdentity
        }
        var state = try state()
        if !state.isBlocked(id) {
            guard state.blocked.count < limits.maximumBlockedIDs else {
                log.warning("Couldn't block \(redacted: id): the block list is full")
                throw ContactsError.blockListFull
            }
            state.blocked.append(id)
        }
        state.endRequests(with: id)
        try commit(state)
        log.info("Blocked \(redacted: id)")
    }

    /// Unblocks `id`. Unblocking an ID that isn't blocked does nothing.
    public func unblock(_ id: Fingerprint) throws {
        var state = try state()
        guard state.isBlocked(id) else {
            log.debug("Unblocked nothing: \(redacted: id) isn't blocked")
            return
        }
        state.blocked.removeAll { $0 == id }
        try commit(state)
        log.info("Unblocked \(redacted: id)")
    }

    // MARK: Wiping

    /// Removes everything the store holds, and its file, even a file it couldn't read. It's what an app's data wipe
    /// runs for the store.
    ///
    /// - Throws: The file store's error; calling it again finishes the job.
    public func removeAll() throws {
        do {
            try files.remove(path)
        } catch {
            log.error("Couldn't remove the contacts file: \(error)")
            throw error
        }
        cachedState = ContactStoreState()
        publish()
        log.info("Removed every contact, request and block")
    }

    /// Adds the store's wipe step to `registry`, so the app's data wipe empties the store. The step's ID is
    /// `contacts:` followed by the path of the store's file, so two stores in one app add two steps.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("contacts:\(path)") { try await self.removeAll() })
    }

    // MARK: State

    /// The state, read from the file the first time, with expired requests ended and handled messages past their time
    /// forgotten.
    func state() throws -> ContactStoreState {
        let now = self.now()
        if var state = cachedState {
            if state.prune(at: now, limits: limits) {
                log.debug("Ended expired requests, and forgot messages past their time")
                cachedState = state
                publish()
            }
            return state
        }
        var state = try loadState()
        if state.prune(at: now, limits: limits) {
            log.debug("Ended expired requests, and forgot messages past their time")
        }
        cachedState = state
        return state
    }

    /// The state in the store's file, or an empty one when there's no file yet.
    private func loadState() throws -> ContactStoreState {
        let data: Data?
        do {
            data = try files.load(path)
        } catch {
            log.error("Couldn't read the contacts file: \(error)")
            throw error
        }
        guard let data else {
            log.debug("No contacts file yet: starting empty")
            return ContactStoreState()
        }
        do {
            let state = try StoredContacts.decode(data)
            log.debug("Read the contacts file: \(state.contacts.count) contact(s), \(state.requests.count) request(s)")
            return state
        } catch {
            log.error("Couldn't decode the contacts file: \(error)")
            throw error
        }
    }

    /// Saves `state` and keeps it, then tells the streams. Saving nothing new writes nothing.
    func commit(_ state: ContactStoreState) throws {
        guard state != cachedState else {
            log.debug("Saved nothing: nothing changed")
            return
        }
        do {
            try files.save(StoredContacts.encode(state), to: path)
        } catch {
            log.error("Couldn't save the contacts file: \(error)")
            throw error
        }
        cachedState = state
        publish()
    }

    /// Sends the current state to every stream ``updates()`` made.
    private func publish() {
        guard !observers.isEmpty, let cachedState else { return }
        let snapshot = cachedState.snapshot(limits: limits)
        for observer in observers.values {
            observer.yield(snapshot)
        }
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
        log.debug("Ended a stream of updates: \(observers.count) open")
    }
}
