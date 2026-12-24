import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitNotifications
import NamusKitTesting
import NamusKitUI
import Synchronization
@testable import NamusKitContactsUI

/// Everything a model test needs: the person's contact store on a file store that fails on command, a clock moved by
/// hand, a log over memory, the delivery the models hand things to, the app's mute list on files that fail on command,
/// the app's block list, and other people with stores of their own who can ask the person, answer them, and open their
/// invites.
@MainActor
final class World {
    let clock: ManualClock
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data("a salt of the test world".utf8))
    let files: FaultInjectingFileStore
    let delivery = RecordingDelivery()
    /// The files the app's mute list keeps, which fail on command.
    let muteFiles: FaultInjectingFileStore
    /// The app's mute list, dated by the world's clock: the one its notifications would follow too.
    let mutes: MuteList
    let format = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")
    /// The app's block list, which the store asks and the models change, dating each block by the world's clock. It's
    /// never started, so it keeps its blocks in memory, as a list does until it reads its store.
    let blocks: BlockList
    let store: ContactStore
    /// The other people's stores, by their fingerprints.
    private var others: [Fingerprint: ContactStore] = [:]

    /// Creates a world whose store keeps `limits` in `base`, dates by a clock `storeLag` behind the models', and names
    /// the person "Me", and whose block list holds `blockLimits`.
    init(
        limits: ContactStore.Limits = ContactStore.Limits(),
        blockLimits: BlockList.Limits = BlockList.Limits(),
        storeLag: Duration = .zero,
        base: any FileStore = InMemoryFileStore()
    ) {
        let clock = ManualClock(startDate: testStartDate)
        self.clock = clock
        files = FaultInjectingFileStore(base)
        let muteFiles = FaultInjectingFileStore()
        self.muteFiles = muteFiles
        mutes = MuteList(store: muteFiles, now: { clock.date })
        // A clock of its own for the saves it never makes, so the world's clock waits only for the models.
        blocks = BlockList(
            store: InMemoryBlockListStore(),
            limits: blockLimits,
            clock: ManualClock(),
            now: { clock.date }
        )
        let blocked = blocks.reader
        let lag = storeLag.timeInterval
        store = ContactStore(
            identity: Cast.person,
            profile: Profile(name: "Me"),
            files: files,
            limits: limits,
            now: { clock.date - lag },
            isBlocked: { blocked.isBlocked(PersonID($0)) }
        )
    }

    /// A log over the world's memory sink, writing everything, dated by the world's clock.
    var log: Log {
        let clock = clock
        return Log(category: "test", sink: sink, minimumLevel: .debug, redactor: redactor, now: { clock.date })
    }

    /// The date by the world's clock.
    var now: @Sendable () -> Date {
        let clock = clock
        return { clock.date }
    }

    // MARK: People

    /// The store of `identity`'s person, named `name`, made the first time it's asked for.
    func otherStore(of identity: Identity, name: String? = nil) -> ContactStore {
        if let store = others[identity.id] { return store }
        let clock = clock
        let store = ContactStore(
            identity: identity,
            profile: Profile(name: name),
            files: InMemoryFileStore(),
            now: { clock.date }
        )
        others[identity.id] = store
        return store
    }

    /// Blocks `identity`'s person in the app's block list, as another of the app's screens would.
    func block(_ identity: Identity) async throws {
        try await blocks.block(.person(PersonID(identity.id)))
    }

    /// Saves `identity`'s person as one of the person's contacts.
    @discardableResult
    func addContact(
        _ identity: Identity,
        name: String?,
        nickname: String? = nil,
        isVerified: Bool = false
    ) async throws -> Contact {
        let contact = makeContact(
            identity,
            name: name,
            nickname: nickname,
            isVerified: isVerified,
            dateAdded: clock.date
        )
        try await store.save(contact)
        return contact
    }

    /// Saves `contact` in the person's file through a store of its own, so the world's store finds it there when it
    /// first reads the file.
    func addContactToFile(_ contact: Contact) async throws {
        let writer = ContactStore(identity: Cast.person, files: files, now: now)
        try await writer.save(contact)
    }

    /// Has `identity`'s person, calling themselves `name`, ask the person to become a contact, with `invite` if
    /// given, and delivers the request.
    @discardableResult
    func receiveRequest(
        from identity: Identity,
        name: String?,
        using invite: Invite? = nil,
        inPerson: Bool = false
    ) async throws -> ContactStore.ReceivedChange {
        let theirs = otherStore(of: identity, name: name)
        let message: ContactMessage
        if let invite {
            message = try await theirs.makeRequest(using: invite, inPerson: inPerson)
        } else {
            message = try await theirs.makeRequest(to: Cast.person.publicIdentity)
        }
        return try await store.receive(message.data)
    }

    /// Has the person ask `identity`'s person, who calls themselves `name`; the request isn't delivered.
    func sendRequest(to identity: Identity, name: String?) async throws {
        _ = try await store.makeRequest(to: identity.publicIdentity, knownProfile: Profile(name: name))
    }

    /// Delivers `message`, which the models handed over, to its recipient's store.
    @discardableResult
    func deliver(_ message: ContactMessage) async throws -> ContactStore.ReceivedChange {
        guard let theirs = others[message.recipient.fingerprint] else {
            preconditionFailure("No store for the message's recipient")
        }
        return try await theirs.receive(message.data)
    }

    // MARK: Models

    /// A contact list over the world's store, told that the contacts in `newKeys` have new keys.
    func list(
        policy: ContactListPolicy = ContactListPolicy(locale: Locale(identifier: "en_US")),
        newKeys: Set<Fingerprint> = []
    ) -> ContactListModel {
        ContactListModel(
            contacts: store,
            blocks: blocks,
            delivery: delivery,
            policy: policy,
            clock: clock,
            now: now,
            image: { ImageReference(id: "avatar-\($0.hexEncodedString())") },
            hasNewKeys: { newKeys.contains($0) },
            log: log
        )
    }

    /// The profile of `identity`'s person, told whether they have new keys, with the world's mutes unless it
    /// `keepsMutes` is false.
    func profile(
        of identity: Identity,
        policy: ContactProfilePolicy = ContactProfilePolicy(),
        hasNewKeys: Bool = false,
        keepsMutes: Bool = true
    ) -> ContactProfileModel {
        ContactProfileModel(
            id: identity.id,
            ownIdentity: Cast.person.publicIdentity,
            contacts: store,
            blocks: blocks,
            delivery: delivery,
            mutes: keepsMutes ? mutes : nil,
            policy: policy,
            clock: clock,
            now: now,
            hasNewKeys: { _ in hasNewKeys },
            log: log
        )
    }

    /// The person's invites.
    func invites(policy: InvitePolicy = InvitePolicy()) -> InviteModel {
        InviteModel(
            identity: Cast.person,
            profile: Profile(name: "Me"),
            contacts: store,
            blocks: blocks.reader,
            format: format,
            delivery: delivery,
            policy: policy,
            clock: clock,
            now: now,
            log: log
        )
    }

    /// An invite from `identity`'s person, calling themselves `name`, lasting `lifetime`, as a link.
    func link(from identity: Identity, name: String?, lifetime: TimeInterval = 3_600) throws -> URL {
        let invite = try Invite(signedBy: identity, profile: Profile(name: name), expirationDate: clock.date + lifetime)
        return format.encode(invite)
    }
}

/// A file store whose next load waits until the test lets it go, so a test can act while a model reads its store.
///
/// The held load blocks the thread the store's actor runs on, never the main actor the models and tests run on.
final class GatedFileStore: FileStore {
    private let base = InMemoryFileStore()
    private let isHolding = Mutex(false)
    private let gate = DispatchSemaphore(value: 0)
    private let enteredContinuation: AsyncStream<Void>.Continuation
    /// Yields once each time a held load has begun.
    let entered: AsyncStream<Void>

    init() {
        (entered, enteredContinuation) = AsyncStream.makeStream(of: Void.self)
    }

    /// Makes the next load wait until ``release()``.
    func holdNextLoad() {
        isHolding.withLock { $0 = true }
    }

    /// Lets the held load go on.
    func release() {
        gate.signal()
    }

    /// Waits until a held load has begun.
    func waitForHeldLoad() async {
        for await _ in entered {
            return
        }
    }

    func load(_ path: String) throws -> Data? {
        let holds = isHolding.withLock { isHolding in
            defer { isHolding = false }
            return isHolding
        }
        if holds {
            enteredContinuation.yield()
            gate.wait()
        }
        return try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        try base.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        try base.removeAll()
    }
}
