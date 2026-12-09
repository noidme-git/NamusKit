import Foundation
import NamusKitIdentity
import NamusKitWire

/// A message a ``ContactStore`` made for another person's store: a contact request, or an acceptance of one, sealed so
/// only its recipient can open it.
///
/// Deliver ``data`` to the person whose public identity is ``recipient``, over any transport, and have their app pass
/// it to its store's ``ContactStore/receive(_:)``. The data doesn't say who sent it to anyone but the recipient. Every
/// copy says when it was sent, so a copy delivered twice, or after a newer one, changes nothing.
public struct ContactMessage: Sendable, Hashable {
    /// Who to deliver the message to.
    public let recipient: PublicIdentity

    /// The sealed message.
    public let data: Data
}

/// What a contacts message says: made before it's sealed, or read after it's opened and checked.
///
/// A message is TLV records (see ``RecordFields``), sealed to its recipient with the Identity kit's
/// ``Identity/seal(_:to:authenticating:)``, which signs it for that recipient: only they can open it, opening proves
/// who sent it, and they can't pass it on to someone else as if it were meant for them.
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
        case date = 3
        case sendDate = 4
        case name = 5
        case appData = 6
        case invite = 7
    }

    /// What the message asks or answers.
    var kind: Kind
    /// The request's identifier: the request itself, or the one an acceptance accepts.
    var requestID: UUID
    /// Who sealed and sent the message.
    var sender: PublicIdentity
    /// When the request or acceptance was made, by its sender's clock, in whole seconds.
    var date: Date
    /// When this copy was sent, by its sender's clock, in whole seconds: never before ``date``. A request sent again
    /// keeps its identifier and date, and only this moves on, so a reader can tell a newer copy from an older one.
    var sendDate: Date
    /// What the sender shares about themselves.
    var profile: Profile
    /// The recipient's invite a request was made with, if any. Acceptances carry none.
    var invite: Invite?

    /// The associated data messages are sealed with, so a contacts message never opens as another kind of sealed data.
    static let associatedData = Data("contact-message-v1".utf8)

    /// The longest sealed message this kit opens, in bytes: room for the largest profile and invite, and a limit for
    /// anything else a transport delivers.
    static let maximumSealedLength = 8_192

    /// A copy of `request`, which you sent, from `sender` with `profile`, sent at `now`. Each copy says when it was
    /// sent, never before the request was made, so the recipient can tell the newest copy.
    static func copy(
        of request: ContactRequest,
        from sender: PublicIdentity,
        profile: Profile,
        at now: Date
    ) -> MessageContent {
        MessageContent(
            kind: .request,
            requestID: request.messageID,
            sender: sender,
            date: request.messageDate,
            sendDate: max(RecordValue.truncated(now), request.messageDate),
            profile: profile,
            invite: request.invite
        )
    }

    /// An acceptance of the request `requestID`, from `sender` with `profile`, made at `now`.
    static func acceptance(of requestID: UUID, from sender: PublicIdentity, profile: Profile, at now: Date) -> Self {
        let date = RecordValue.truncated(now)
        return MessageContent(
            kind: .acceptance,
            requestID: requestID,
            sender: sender,
            date: date,
            sendDate: date,
            profile: profile,
            invite: nil
        )
    }

    /// The message sealed by `identity`, its sender, to `recipient`.
    ///
    /// - Throws: The Identity kit's error if CryptoKit can't sign or seal, which isn't expected.
    func sealed(by identity: Identity, to recipient: PublicIdentity) throws -> ContactMessage {
        precondition(sender == identity.publicIdentity, "A message is sealed by its own sender")
        precondition(sendDate >= date, "A copy is never sent before its message was made")
        var records = [
            TLVRecord(tag: Field.kind.rawValue, value: Data([kind.rawValue])),
            TLVRecord(tag: Field.requestID.rawValue, value: requestID.bytes),
            TLVRecord(tag: Field.date.rawValue, value: RecordValue.date(date)),
            TLVRecord(tag: Field.sendDate.rawValue, value: RecordValue.date(sendDate))
        ]
        if let name = profile.name {
            records.append(TLVRecord(tag: Field.name.rawValue, value: Data(name.utf8)))
        }
        if let appData = profile.appData {
            records.append(TLVRecord(tag: Field.appData.rawValue, value: appData))
        }
        if kind == .request, let invite {
            records.append(TLVRecord(tag: Field.invite.rawValue, value: invite.rawRepresentation))
        }
        let body = RecordFields.encode(records)
        let sealed = try identity.seal(body, to: recipient, authenticating: Self.associatedData)
        return ContactMessage(recipient: recipient, data: sealed)
    }

    /// Opens `data` with `identity`, the recipient, checking who sealed it.
    ///
    /// An invite that doesn't parse, is too long or doesn't check out is dropped rather than failing the message: the
    /// request still stands without it.
    ///
    /// - Throws: ``ContactsError/authenticationFailed`` if it wasn't sealed to this identity, was changed, or the
    ///   sender's signature doesn't cover it and this identity as its recipient; ``ContactsError/malformedMessage`` if
    ///   it doesn't parse; and ``ContactsError/unsupportedVersion`` if a newer version of this kit wrote it.
    static func open(_ data: Data, with identity: Identity) throws(ContactsError) -> MessageContent {
        guard data.count <= maximumSealedLength else { throw .malformedMessage }
        let opened: (message: Data, sender: PublicIdentity)
        do {
            opened = try identity.open(data, authenticating: associatedData)
        } catch .malformedSealedData {
            throw .malformedMessage
        } catch .unsupportedVersion {
            throw .unsupportedVersion
        } catch {
            throw .authenticationFailed
        }
        let fields = try RecordFields(decoding: opened.message, malformed: .malformedMessage)
        // A kind this version doesn't know comes from a newer one.
        guard let kind = Kind(rawValue: try fields.byte(Field.kind.rawValue)) else { throw .unsupportedVersion }
        let date = try fields.date(Field.date.rawValue)
        let sendDate = try fields.date(Field.sendDate.rawValue)
        guard sendDate >= date else { throw .malformedMessage }
        // Invite.decode refuses one that's too long, so a long one is dropped like any other that doesn't parse.
        let invite = fields.unlimitedData(Field.invite.rawValue).flatMap { try? Invite.decode($0) }
        return MessageContent(
            kind: kind,
            requestID: try fields.uuid(Field.requestID.rawValue),
            sender: opened.sender,
            date: date,
            sendDate: sendDate,
            profile: Profile(
                name: try fields.optionalText(
                    Field.name.rawValue,
                    maximumLength: NameCleaning.maximumReceivedByteCount
                ),
                checkedAppData: try fields.optionalData(
                    Field.appData.rawValue,
                    maximumLength: Profile.maximumAppDataLength
                )
            ),
            invite: kind == .request ? invite : nil
        )
    }
}
