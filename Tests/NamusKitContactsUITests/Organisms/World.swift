import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import NamusKitUI
@testable import NamusKitContactsUI

/// Everything a model test needs: the person's contact store on a file store that fails on command, a clock moved by
/// hand, a log over memory, the delivery and mutes the models hand things to, and other people with stores of their
/// own who can ask the person, answer them, and open their invites.
@MainActor
final class World {
    let clock: ManualClock
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data("a salt of the test world".utf8))
    let files = FaultInjectingFileStore()
    let delivery = RecordingDelivery()
    let mutes = InMemoryMutes()
    let format = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")
    let store: ContactStore
    /// The other people's stores, by their fingerprints.
    private var others: [Fingerprint: ContactStore] = [:]

    /// Creates a world whose store keeps `limits`, and names the person "Me".
    init(limits: ContactStore.Limits = ContactStore.Limits()) {
        let clock = ManualClock(startDate: testStartDate)
        self.clock = clock
        store = ContactStore(
            identity: Cast.person,
            profile: Profile(name: "Me"),
            files: files,
            limits: limits,
            now: { clock.date }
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

    /// A contact list over the world's store.
    func list(policy: ContactListPolicy = ContactListPolicy(locale: Locale(identifier: "en_US"))) -> ContactListModel {
        ContactListModel(
            contacts: store,
            delivery: delivery,
            policy: policy,
            clock: clock,
            now: now,
            image: { ImageReference(id: "avatar-\($0.hexEncodedString())") },
            log: log
        )
    }

    /// The profile of `identity`'s person.
    func profile(
        of identity: Identity,
        sharesUnverifiedContacts: Bool = false,
        hasNewKeys: Bool = false
    ) -> ContactProfileModel {
        ContactProfileModel(
            id: identity.id,
            ownIdentity: Cast.person.publicIdentity,
            contacts: store,
            mutes: mutes,
            sharesUnverifiedContacts: sharesUnverifiedContacts,
            hasNewKeys: hasNewKeys,
            clock: clock,
            now: now,
            log: log
        )
    }

    /// The person's invites.
    func invites(policy: InvitePolicy = InvitePolicy()) -> InviteModel {
        InviteModel(
            identity: Cast.person,
            profile: Profile(name: "Me"),
            contacts: store,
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
