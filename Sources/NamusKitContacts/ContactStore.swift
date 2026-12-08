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
/// let request = try await contacts.sendRequest(using: invite, inPerson: true)
/// try await transport.send(request.data, to: request.recipient)
///
/// if case .requestReceived(let request) = try await contacts.receive(data) { show(request) }
/// ```
///
/// Two people become contacts when one accepts the other's request, or when each asks the other. There's at most one
/// pending request with each person: a newer request from someone replaces their older one, the store keeps the newest
/// ``Limits/maximumIncomingRequests`` from others, and a request expires after ``Limits/requestLifetime``. Declining is
/// silent, and a copy of a request already handled changes nothing, so a request you declined doesn't come back when a
/// transport delivers it again. Messages from someone you blocked are ignored.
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

    private let identity: Identity
    private let files: any FileStore
    private let limits: Limits
    private let now: @Sendable () -> Date
    private var profile: Profile

    /// The state as last loaded or saved; nil until it's been read.
    private var cachedState: ContactStoreState?

    /// The continuations of the streams ``updates()`` made.
    private var observers: [UUID: AsyncStream<Snapshot>.Continuation] = [:]

    /// Creates a store.
    ///
    /// - Parameters:
    ///   - identity: Your identity. It signs your requests and acceptances, and opens what's sealed to you.
    ///   - profile: What your requests and acceptances tell people about you. Change it with ``setProfile(_:)``. If its
    ///     app data is too long, asking and accepting throw ``ContactsError/appDataTooLong`` until you do.
    ///   - files: Where the state is kept, such as a `DiskFileStore` with data protection.
    ///   - path: The file the state lives in, within `files`. `"contacts"` by default.
    ///   - limits: How many requests and blocked identities the store keeps, and how long requests last.
    ///   - now: The clock that dates requests, contacts and expirations.
    public init(
        identity: Identity,
        profile: Profile = Profile(),
        files: any FileStore,
        path: String = "contacts",
        limits: Limits = Limits(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        precondition(limits.maximumIncomingRequests > 0, "A store must keep at least one incoming request")
        precondition(limits.maximumBlockedIDs >= 0, "A store can't keep a negative number of blocked IDs")
        precondition(limits.requestLifetime > .zero, "Requests must last some time")
        self.identity = identity
        self.profile = profile
        self.files = files
        self.path = path
        self.limits = limits
        self.now = now
    }

    deinit {
        observers.values.forEach { $0.finish() }
    }

    // MARK: Your profile

    /// Sets what your requests and acceptances tell people about you from now on, including requests you send again.
    ///
    /// - Throws: ``ContactsError/appDataTooLong`` if its app data is longer than ``Profile/maximumAppDataLength``.
    public func setProfile(_ profile: Profile) throws(ContactsError) {
        try profile.checkShareable()
        self.profile = profile
    }

    // MARK: Reading

    /// Everything the store holds now.
    public func snapshot() throws -> Snapshot {
        try state().snapshot
    }

    /// The store's contents now, and again after every change, for as long as the stream is iterated.
    ///
    /// The stream holds only the newest snapshot a slow reader hasn't taken yet. It finishes when the store goes.
    public func updates() throws -> AsyncStream<Snapshot> {
        let snapshot = try state().snapshot
        let (stream, continuation) = AsyncStream.makeStream(of: Snapshot.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.removeObserver(id) }
        }
        continuation.yield(snapshot)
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
    /// - Throws: ``ContactsError/ownIdentity`` for your own identity.
    public func save(_ contact: Contact) throws {
        guard contact.id != identity.fingerprint else { throw ContactsError.ownIdentity }
        var state = try state()
        state.contacts[contact.id] = contact
        try commit(state)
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
        guard var contact = state.contacts[id] else { throw ContactsError.notFound }
        change(&contact)
        state.contacts[id] = contact
        try commit(state)
        return contact
    }

    /// Removes the contact with `id`, and takes back a request you sent them. Removing an ID that isn't a contact does
    /// nothing.
    ///
    /// They aren't told. A request from them later waits for your answer like anyone's.
    public func remove(_ id: Fingerprint) throws {
        var state = try state()
        guard state.contacts.removeValue(forKey: id) != nil else { return }
        if let waiting = state.pendingRequest(with: id, direction: .outgoing) {
            state.end(waiting, as: .cancelled)
        }
        try commit(state)
    }

    // MARK: Requests

    /// Asks the person with `publicIdentity` to become contacts, and returns the request to deliver to them.
    ///
    /// If they've asked you already, this accepts their request instead: they become a contact, and the message is your
    /// acceptance. If you've asked them already, it's that request again, for when it may not have arrived.
    ///
    /// - Parameters:
    ///   - publicIdentity: Who to ask.
    ///   - profile: What you know of them so far, such as the name a group shows for them, to show while the request
    ///     waits. Their acceptance brings their own.
    /// - Returns: The request, or your acceptance, to deliver to them.
    /// - Throws: ``ContactsError/ownIdentity`` for your own identity, ``ContactsError/blocked`` if you blocked them,
    ///   or ``ContactsError/appDataTooLong`` if your profile's app data is too long.
    public func sendRequest(to publicIdentity: PublicIdentity, profile: Profile = Profile()) throws -> ContactMessage {
        try ask(publicIdentity, knownProfile: profile, invite: nil, inPerson: false)
    }

    /// Asks the person whose invite you opened to become contacts, and returns the request to deliver to them.
    ///
    /// The request carries the invite, so their store tells them it came with one of their invites, and their app may
    /// accept it without asking. Otherwise it works like ``sendRequest(to:profile:)``; asking again with an invite your
    /// waiting request didn't carry makes a new request that replaces it.
    ///
    /// - Parameters:
    ///   - invite: Their invite.
    ///   - inPerson: Whether you scanned the invite from their own screen, in person, which shows the keys are theirs:
    ///     the contact the request makes is verified. False by default.
    /// - Returns: The request, or your acceptance, to deliver to them.
    /// - Throws: ``ContactsError/ownIdentity`` for your own invite, ``ContactsError/blocked`` if you blocked them, or
    ///   ``ContactsError/appDataTooLong`` if your profile's app data is too long.
    public func sendRequest(using invite: Invite, inPerson: Bool = false) throws -> ContactMessage {
        try ask(invite.publicIdentity, knownProfile: invite.profile, invite: invite, inPerson: inPerson)
    }

    /// Accepts the request `id`'s person sent you: they become a contact, and the reply tells them.
    ///
    /// - Returns: The contact, and your acceptance to deliver to them.
    /// - Throws: ``ContactsError/notFound`` if no request from them is waiting, or ``ContactsError/appDataTooLong`` if
    ///   your profile's app data is too long.
    public func acceptRequest(from id: Fingerprint) throws -> (contact: Contact, reply: ContactMessage) {
        var state = try state()
        guard let request = state.pendingRequest(with: id, direction: .incoming) else { throw ContactsError.notFound }
        let now = self.now()
        let reply = try acceptance(of: request.messageID, to: request.publicIdentity, at: now)
        let contact = state.accept(request, verified: false, at: now)
        try commit(state)
        return (contact, reply)
    }

    /// Declines the request `id`'s person sent you. They aren't told, and a copy of the same request delivered again
    /// changes nothing; a new request from them waits for your answer again. To hear from them no more, block them.
    ///
    /// - Throws: ``ContactsError/notFound`` if no request from them is waiting.
    public func declineRequest(from id: Fingerprint) throws {
        var state = try state()
        guard let request = state.pendingRequest(with: id, direction: .incoming) else { throw ContactsError.notFound }
        state.end(request, as: .declined)
        try commit(state)
    }

    /// Takes back the request you sent `id`'s person. Their acceptance, if it comes anyway, waits for your answer as a
    /// request from them.
    ///
    /// - Throws: ``ContactsError/notFound`` if no request to them is waiting.
    public func cancelRequest(to id: Fingerprint) throws {
        var state = try state()
        guard let request = state.pendingRequest(with: id, direction: .outgoing) else { throw ContactsError.notFound }
        state.end(request, as: .cancelled)
        try commit(state)
    }

    /// Reads a message another store made for you, and applies it.
    ///
    /// - Parameter data: The ``ContactMessage/data`` that arrived.
    /// - Returns: What the message changed, and the reply to deliver, when there is one.
    /// - Throws: ``ContactsError/authenticationFailed`` if it isn't sealed and signed for you by its sender;
    ///   ``ContactsError/malformedMessage`` if it doesn't parse; ``ContactsError/unsupportedVersion`` if a newer
    ///   version of this kit wrote it; or ``ContactsError/ownIdentity`` if you sent it.
    public func receive(_ data: Data) throws -> ReceiveResult {
        let message = try MessageContent.open(data, with: identity)
        guard message.sender.fingerprint != identity.fingerprint else { throw ContactsError.ownIdentity }
        var state = try state()
        let now = self.now()
        let result: ReceiveResult
        switch state.apply(message, ownIdentity: identity.publicIdentity, at: now, limits: limits) {
        case .requestReceived(let request):
            result = .requestReceived(request)
        case .contactAdded(let contact, let requestID):
            let reply = try requestID.map { try acceptance(of: $0, to: message.sender, at: now) }
            result = .contactAdded(contact, reply: reply)
        case .contactAskedAgain(let contact, let requestID):
            result = .contactAskedAgain(contact, reply: try acceptance(of: requestID, to: message.sender, at: now))
        case .ignored(let reason):
            result = .ignored(reason)
        }
        try commit(state)
        return result
    }

    // MARK: Blocking

    /// Blocks `id`: their requests and acceptances are ignored from now on, and pending requests with them end. A
    /// contact you block stays a contact; remove them too if you want them gone.
    ///
    /// - Throws: ``ContactsError/ownIdentity`` for your own ID, or ``ContactsError/blockListFull`` if the store blocks
    ///   ``Limits/maximumBlockedIDs`` identities already.
    public func block(_ id: Fingerprint) throws {
        guard id != identity.fingerprint else { throw ContactsError.ownIdentity }
        var state = try state()
        if !state.isBlocked(id) {
            guard state.blocked.count < limits.maximumBlockedIDs else { throw ContactsError.blockListFull }
            state.blocked.append(id)
        }
        for request in state.requests where request.id == id {
            state.end(request, as: .blocked)
        }
        try commit(state)
    }

    /// Unblocks `id`. Unblocking an ID that isn't blocked does nothing.
    public func unblock(_ id: Fingerprint) throws {
        var state = try state()
        state.blocked.removeAll { $0 == id }
        try commit(state)
    }

    // MARK: Wiping

    /// Removes everything the store holds, and its file, even a file it couldn't read. It's what an app's data wipe
    /// runs for the store.
    ///
    /// - Throws: The file store's error; calling it again finishes the job.
    public func removeAll() throws {
        try files.remove(path)
        cachedState = ContactStoreState()
        publish()
    }

    /// Adds the store's wipe step to `registry`, so the app's data wipe empties the store. The step's ID is
    /// `contacts:` followed by the path of the store's file, so two stores in one app add two steps.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("contacts:\(path)") { try await self.removeAll() })
    }

    // MARK: Messages

    /// Asks `publicIdentity`'s person, accepts the request they sent, or repeats yours; see the `sendRequest` methods.
    private func ask(
        _ publicIdentity: PublicIdentity,
        knownProfile: Profile,
        invite: Invite?,
        inPerson: Bool
    ) throws -> ContactMessage {
        guard publicIdentity.fingerprint != identity.fingerprint else { throw ContactsError.ownIdentity }
        try profile.checkShareable()
        var state = try state()
        guard !state.isBlocked(publicIdentity.fingerprint) else { throw ContactsError.blocked }
        let now = self.now()
        let message: ContactMessage
        switch state.ask(publicIdentity, knownProfile: knownProfile, invite: invite, inPerson: inPerson, at: now) {
        case .accepted(_, let requestID):
            message = try acceptance(of: requestID, to: publicIdentity, at: now)
        case .requestWaiting(let request):
            message = try MessageContent(
                kind: .request,
                requestID: request.messageID,
                sender: identity.publicIdentity,
                date: request.sentDate,
                profile: profile,
                invite: request.invite
            ).sealed(by: identity, to: publicIdentity)
        }
        try commit(state)
        return message
    }

    /// Your acceptance of the request `requestID`, for `recipient`, who sent it.
    private func acceptance(of requestID: UUID, to recipient: PublicIdentity, at now: Date) throws -> ContactMessage {
        try profile.checkShareable()
        return try MessageContent(
            kind: .acceptance,
            requestID: requestID,
            sender: identity.publicIdentity,
            date: RecordValue.truncated(now),
            profile: profile,
            invite: nil
        ).sealed(by: identity, to: recipient)
    }

    // MARK: State

    /// The state, read from the file the first time, with expired requests ended and handled messages past their time
    /// forgotten.
    private func state() throws -> ContactStoreState {
        let now = self.now()
        if var state = cachedState {
            if state.prune(at: now, lifetime: limits.lifetime, maximumHandled: limits.maximumHandledRequests) {
                cachedState = state
                publish()
            }
            return state
        }
        var state = try files.load(path).map { try StoredContacts.decode($0) } ?? ContactStoreState()
        _ = state.prune(at: now, lifetime: limits.lifetime, maximumHandled: limits.maximumHandledRequests)
        cachedState = state
        return state
    }

    /// Saves `state` and keeps it, then tells the streams. Saving nothing new writes nothing.
    private func commit(_ state: ContactStoreState) throws {
        guard state != cachedState else { return }
        try files.save(StoredContacts.encode(state), to: path)
        cachedState = state
        publish()
    }

    /// Sends the current state to every stream ``updates()`` made.
    private func publish() {
        guard !observers.isEmpty, let cachedState else { return }
        let snapshot = cachedState.snapshot
        for observer in observers.values {
            observer.yield(snapshot)
        }
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }
}
