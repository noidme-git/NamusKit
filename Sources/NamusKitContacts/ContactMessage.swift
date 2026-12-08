import Foundation
import NamusKitIdentity
import NamusKitWire

/// A message a ``ContactStore`` made for another person's store: a contact request, or an acceptance of one, sealed so
/// only its recipient can open it.
///
/// Deliver ``data`` to the person whose public identity is ``recipient``, over any transport, and have their app pass
/// it to its store's ``ContactStore/receive(_:)``. The data doesn't say who sent it to anyone but the recipient, and a
/// copy delivered twice changes nothing the second time.
public struct ContactMessage: Sendable, Hashable {
    /// Who to deliver the message to.
    public let recipient: PublicIdentity

    /// The sealed message.
    public let data: Data
}

/// What a contacts message says: made before it's signed and sealed, or read after it's opened and checked.
///
/// Inside the seal, a message is ``SignedRecords`` under the label `contact-message-v1`, signed by its sender. The
/// signature covers the recipient's fingerprint, so a recipient can't pass a message on to someone else as if it were
/// meant for them.
struct MessageContent: Sendable, Hashable {
    /// What a message asks or answers.
    enum Kind: UInt8, Sendable {
        /// Asks the recipient to become contacts.
        case request = 1
        /// Accepts a request the recipient sent.
        case acceptance = 2
    }

    /// The tags of a message's fields.
    enum Field: UInt64 {
        case kind = 1
        case requestID = 2
        case sender = 3
        case recipient = 4
        case date = 5
        case name = 6
        case appData = 7
        case invite = 8
    }

    /// What the message asks or answers.
    var kind: Kind
    /// The request's identifier: the request itself, or the one an acceptance accepts.
    var requestID: UUID
    /// Who signed and sent the message. Opening a message checks that it was meant for the identity that opened it.
    var sender: PublicIdentity
    /// When it was made, by its sender's clock, in whole seconds.
    var date: Date
    /// What the sender shares about themselves.
    var profile: Profile
    /// The recipient's invite a request was made with, if any. Acceptances carry none.
    var invite: Invite?

    /// The signed layout of messages.
    static let format = SignedRecords(label: "contact-message-v1")

    /// The associated data messages are sealed with, so a contacts message never opens as another kind of sealed data.
    static let associatedData = Data("contact-message-v1".utf8)

    /// The longest sealed message this kit opens, in bytes: room for the largest profile and invite, and a limit for
    /// anything else a transport delivers.
    static let maximumSealedLength = 8_192

    /// The message signed by `identity`, its sender, and sealed to `recipient`.
    ///
    /// - Throws: The Identity kit's error if CryptoKit can't seal, or ``ContactsError/signingFailed`` if it can't sign,
    ///   neither of which is expected.
    func sealed(by identity: Identity, to recipient: PublicIdentity) throws -> ContactMessage {
        precondition(sender == identity.publicIdentity, "A message is signed by its own sender")
        var records = [
            TLVRecord(tag: Field.kind.rawValue, value: Data([kind.rawValue])),
            TLVRecord(tag: Field.requestID.rawValue, value: requestID.bytes),
            TLVRecord(tag: Field.sender.rawValue, value: sender.rawRepresentation),
            TLVRecord(tag: Field.recipient.rawValue, value: recipient.fingerprint.rawRepresentation),
            TLVRecord(tag: Field.date.rawValue, value: RecordValue.date(date))
        ]
        if let name = profile.name {
            records.append(TLVRecord(tag: Field.name.rawValue, value: Data(name.utf8)))
        }
        if let appData = profile.appData {
            records.append(TLVRecord(tag: Field.appData.rawValue, value: appData))
        }
        if kind == .request, let invite {
            records.append(TLVRecord(tag: Field.invite.rawValue, value: invite.encoded))
        }
        let signed = try Self.format.encode(records, signedWith: identity.signingKey)
        let sealed = try recipient.agreementKey.seal(signed, authenticating: Self.associatedData)
        return ContactMessage(recipient: recipient, data: sealed)
    }

    /// Opens `data` with `identity`, the recipient, and checks the sender's signature.
    ///
    /// An invite that doesn't parse or check out is dropped rather than failing the message: the request still stands
    /// without it.
    ///
    /// - Throws: ``ContactsError/authenticationFailed`` if it wasn't sealed to this identity, was changed, or the
    ///   sender's signature doesn't cover it and this identity as its recipient; ``ContactsError/malformedMessage`` if
    ///   it doesn't parse; and ``ContactsError/unsupportedVersion`` if a newer version of this kit wrote it.
    static func open(_ data: Data, with identity: Identity) throws(ContactsError) -> MessageContent {
        guard data.count <= maximumSealedLength else { throw .malformedMessage }
        let plaintext: Data
        do {
            plaintext = try identity.agreementKey.open(data, authenticating: associatedData)
        } catch IdentityError.malformedSealedData {
            throw .malformedMessage
        } catch {
            throw .authenticationFailed
        }
        let signed = try format.decode(plaintext, malformed: .malformedMessage)
        let fields = try RecordFields(signed.records, malformed: .malformedMessage)
        let sender = try fields.publicIdentity(Field.sender.rawValue)
        guard signed.isSigned(by: sender.verifyingKey),
              try fields.fingerprint(Field.recipient.rawValue) == identity.fingerprint else {
            throw .authenticationFailed
        }
        // A kind this version doesn't know comes from a newer one.
        guard let kind = Kind(rawValue: try fields.byte(Field.kind.rawValue)) else { throw .unsupportedVersion }
        let invite = try fields.optionalData(Field.invite.rawValue, maximumLength: Invite.maximumEncodedLength)
            .flatMap { try? Invite.decode($0) }
        return MessageContent(
            kind: kind,
            requestID: try fields.uuid(Field.requestID.rawValue),
            sender: sender,
            date: try fields.date(Field.date.rawValue),
            profile: Profile(
                name: try fields.optionalText(
                    Field.name.rawValue,
                    maximumLength: NameCleaning.maximumReceivedByteCount
                ),
                appData: try fields.optionalData(Field.appData.rawValue, maximumLength: Profile.maximumAppDataLength)
            ),
            invite: kind == .request ? invite : nil
        )
    }
}
