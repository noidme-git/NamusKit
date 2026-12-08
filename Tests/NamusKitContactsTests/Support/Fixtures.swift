import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import NamusKitWire
import Synchronization
import Testing

/// A clock tests set and move by hand.
final class TestClock: Sendable {
    private let current: Mutex<Date>

    /// A clock at `start`: 15 January 2027 by default, a whole second.
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        current = Mutex(start)
    }

    /// The time now.
    var now: Date {
        current.withLock { $0 }
    }

    /// Moves the clock on by `seconds`.
    func advance(by seconds: TimeInterval) {
        current.withLock { $0 += seconds }
    }

    /// The clock as a store reads it.
    var reading: @Sendable () -> Date {
        { self.now }
    }
}

/// One person's device: an identity, and a contact store over in-memory files on a shared clock.
struct Device {
    let identity: Identity
    let files: TestFileStore
    let clock: TestClock
    let limits: ContactStore.Limits
    let store: ContactStore

    /// A device for someone called `name`.
    init(_ name: String, clock: TestClock, limits: ContactStore.Limits = ContactStore.Limits()) {
        self.init(identity: Identity(), name: name, files: TestFileStore(), clock: clock, limits: limits)
    }

    private init(
        identity: Identity,
        name: String?,
        files: TestFileStore,
        clock: TestClock,
        limits: ContactStore.Limits
    ) {
        self.identity = identity
        self.files = files
        self.clock = clock
        self.limits = limits
        store = ContactStore(
            identity: identity,
            profile: Profile(name: name),
            files: files,
            limits: limits,
            now: clock.reading
        )
    }

    /// The same identity and files in a new store, as after the app starts again.
    func restarted() -> Device {
        Device(identity: identity, name: nil, files: files, clock: clock, limits: limits)
    }

    /// The device's public identity.
    var publicIdentity: PublicIdentity {
        identity.publicIdentity
    }

    /// The device's contact ID, as others know it.
    var id: Fingerprint {
        identity.fingerprint
    }

    /// Asks `other`, and has `other` receive it: the request waiting on their device.
    func asks(_ other: Device) async throws -> ContactRequest {
        let message = try await store.sendRequest(to: other.publicIdentity)
        return try #require(try await other.store.receive(message.data).receivedRequest)
    }

    /// An invite to this device that lasts `lifetime` seconds from the clock's now.
    func invite(lasting lifetime: TimeInterval = 600, profile: Profile = Profile(name: "Inviter")) throws -> Invite {
        try Invite(signedBy: identity, profile: profile, expirationDate: clock.now.addingTimeInterval(lifetime))
    }
}

extension ContactStore.ReceiveResult {
    /// The request that's waiting, if the result is one.
    var receivedRequest: ContactRequest? {
        switch self {
        case .requestReceived(let request): request
        default: nil
        }
    }

    /// The contact added and the reply to deliver, if the result is one.
    var addedContact: (contact: Contact, reply: ContactMessage?)? {
        switch self {
        case .contactAdded(let contact, let reply): (contact, reply)
        default: nil
        }
    }

    /// The contact who asked again and the reply to deliver, if the result is one.
    var contactAskingAgain: (contact: Contact, reply: ContactMessage)? {
        switch self {
        case .contactAskedAgain(let contact, let reply): (contact, reply)
        default: nil
        }
    }

    /// Why the message was ignored, if it was.
    var ignoredReason: ContactStore.IgnoreReason? {
        switch self {
        case .ignored(let reason): reason
        default: nil
        }
    }
}

/// Public identities made from published test keys, for vectors that must not change.
enum KnownIdentities {
    /// The public key of RFC 8032's first Ed25519 test, with RFC 7748's first X25519 public key (Alice's).
    static func first() throws -> PublicIdentity {
        try identity(
            verifyingKey: "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
            agreementKey: "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
        )
    }

    /// The public key of RFC 8032's second Ed25519 test, with RFC 7748's second X25519 public key (Bob's).
    static func second() throws -> PublicIdentity {
        try identity(
            verifyingKey: "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
            agreementKey: "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"
        )
    }

    private static func identity(verifyingKey: String, agreementKey: String) throws -> PublicIdentity {
        PublicIdentity(
            verifyingKey: try VerifyingKey(rawRepresentation: Hex.decode(verifyingKey)),
            agreementKey: try PublicAgreementKey(rawRepresentation: Hex.decode(agreementKey))
        )
    }
}

/// Builds messages the way a store does, or the way one shouldn't, to test how receiving treats them.
enum MessageForge {
    /// A message from `sender` to `recipient`, signed and sealed as a store would.
    static func message(
        _ kind: MessageContent.Kind,
        from sender: Identity,
        to recipient: PublicIdentity,
        requestID: UUID = UUID(),
        date: Date,
        profile: Profile = Profile(name: "Sender"),
        invite: Invite? = nil
    ) throws -> Data {
        try MessageContent(
            kind: kind,
            requestID: requestID,
            sender: sender.publicIdentity,
            date: RecordValue.truncated(date),
            profile: profile,
            invite: invite
        ).sealed(by: sender, to: recipient).data
    }

    /// Signed records under the message label, sealed to `recipient`: any fields, signed by `signer`.
    static func sealedRecords(
        _ records: [TLVRecord],
        signedBy signer: Identity,
        to recipient: PublicIdentity
    ) throws -> Data {
        let signed = try MessageContent.format.encode(records, signedWith: signer.signingKey)
        return try recipient.agreementKey.seal(signed, authenticating: MessageContent.associatedData)
    }

    /// The fields of a request from `sender` to `recipient`, as a store writes them.
    static func requestRecords(from sender: Identity, to recipient: PublicIdentity, date: Date) -> [TLVRecord] {
        [
            TLVRecord(tag: MessageContent.Field.kind.rawValue, value: Data([MessageContent.Kind.request.rawValue])),
            TLVRecord(tag: MessageContent.Field.requestID.rawValue, value: UUID().bytes),
            TLVRecord(tag: MessageContent.Field.sender.rawValue, value: sender.publicIdentity.rawRepresentation),
            TLVRecord(tag: MessageContent.Field.recipient.rawValue, value: recipient.fingerprint.rawRepresentation),
            TLVRecord(tag: MessageContent.Field.date.rawValue, value: RecordValue.date(date))
        ]
    }
}
