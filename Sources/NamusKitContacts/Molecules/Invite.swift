import Foundation
import NamusKitIdentity
import NamusKitWire

/// An invitation to become someone's contact: their public identity and profile, signed by them, until an expiration
/// date.
///
/// Make one with your identity, then share it as a link or a QR code with an ``InviteLinkFormat``. Whoever opens it
/// gets your keys and profile, checked against your signature, and can send you a contact request with it; your
/// ``ContactStore`` then tells you which of your invites the request came with.
///
/// ```swift
/// let invite = try Invite(signedBy: identity, profile: profile, expirationDate: .now + 24 * 60 * 60)
/// let url = links.encode(invite)
/// ```
///
/// An invite is a pass anyone holding it can use, so give each one only the life it needs: minutes for a code shown in
/// person, days for a link sent to one person. Nothing in an invite is secret, and its signature covers every field,
/// so it can't be changed without the change showing.
public struct Invite: Identifiable, Sendable, Hashable {
    /// A random identifier that tells this invite apart from every other, even one with the same details.
    public let id: UUID

    /// The public identity of whoever made the invite: the person it adds.
    public let publicIdentity: PublicIdentity

    /// What the inviter shares about themselves.
    public let profile: Profile

    /// When the invite stops working: from this moment on, reading it throws ``ContactsError/expired``. Invites carry
    /// whole seconds, so the fraction of a second is dropped when one is made.
    public let expirationDate: Date

    /// The invite's signed bytes, as links and messages carry them: for sharing it another way, such as over NFC or
    /// in a QR code of the app's own. Read them back with ``init(rawRepresentation:at:)``.
    public let rawRepresentation: Data

    /// The longest invite this kit reads, in bytes: room for the largest profile with the signature and every field.
    static let maximumEncodedLength = 2_048

    /// The signed layout of invites, under the label `contact-invite-v1`.
    static let format = SignedRecords(label: "contact-invite-v1")

    /// The tags of an invite's fields.
    enum Field: UInt64 {
        case id = 1
        case publicIdentity = 2
        case expirationDate = 3
        case name = 4
        case appData = 5
    }

    /// Makes an invite to `identity` and signs it.
    ///
    /// - Parameters:
    ///   - identity: Your identity: the invite carries its public half and its signature.
    ///   - profile: What you share about yourself with whoever opens it.
    ///   - expirationDate: When it stops working. Whole seconds only: the fraction of a second is dropped.
    /// - Throws: ``ContactsError/signingFailed`` if CryptoKit can't sign, which isn't expected.
    public init(signedBy identity: Identity, profile: Profile = Profile(), expirationDate: Date) throws(ContactsError) {
        let id = UUID()
        let expirationDate = RecordValue.truncated(expirationDate)
        var records = [
            TLVRecord(tag: Field.id.rawValue, value: id.bytes),
            TLVRecord(tag: Field.publicIdentity.rawValue, value: identity.publicIdentity.rawRepresentation),
            TLVRecord(tag: Field.expirationDate.rawValue, value: RecordValue.date(expirationDate))
        ]
        if let name = profile.name {
            records.append(TLVRecord(tag: Field.name.rawValue, value: Data(name.utf8)))
        }
        if let appData = profile.appData {
            records.append(TLVRecord(tag: Field.appData.rawValue, value: appData))
        }
        self.init(
            id: id,
            publicIdentity: identity.publicIdentity,
            profile: profile,
            expirationDate: expirationDate,
            rawRepresentation: try Self.format.encode(records, signedWith: identity.signingKey)
        )
    }

    private init(
        id: UUID,
        publicIdentity: PublicIdentity,
        profile: Profile,
        expirationDate: Date,
        rawRepresentation: Data
    ) {
        self.id = id
        self.publicIdentity = publicIdentity
        self.profile = profile
        self.expirationDate = expirationDate
        self.rawRepresentation = rawRepresentation
    }

    /// Reads an invite from its ``rawRepresentation``, checking its signature and its expiration date.
    ///
    /// - Parameters:
    ///   - rawRepresentation: The invite's signed bytes.
    ///   - date: The time to check the expiration date against, by the app's clock.
    /// - Throws: ``ContactsError/malformedInvite`` if the bytes don't parse, ``ContactsError/unsupportedVersion`` if
    ///   a newer version of this kit made them, ``ContactsError/authenticationFailed`` if they were changed or the
    ///   signature isn't the inviter's, and ``ContactsError/expired`` if the expiration date has passed.
    public init(rawRepresentation: some DataProtocol, at date: Date) throws(ContactsError) {
        let invite = try Self.decode(Data(rawRepresentation))
        guard !invite.isExpired(at: date) else { throw .expired }
        self = invite
    }

    /// Whether the invite has stopped working at `date`: whether its ``expirationDate`` has come.
    public func isExpired(at date: Date) -> Bool {
        date >= expirationDate
    }

    /// The invite in `bytes`, its signature checked; its expiration date isn't.
    ///
    /// Fields this version doesn't know are skipped; the signature still covers them. The name is cleaned like every
    /// ``Profile`` name.
    ///
    /// - Throws: ``ContactsError/malformedInvite`` if the bytes don't parse, ``ContactsError/unsupportedVersion`` if
    ///   they start with another format version, and ``ContactsError/authenticationFailed`` if the signature isn't the
    ///   inviter's over these fields.
    static func decode(_ bytes: Data) throws(ContactsError) -> Invite {
        guard bytes.count <= maximumEncodedLength else { throw .malformedInvite }
        let signed = try format.decode(bytes, malformed: .malformedInvite)
        let fields = try RecordFields(signed.records, malformed: .malformedInvite)
        let publicIdentity = try fields.publicIdentity(Field.publicIdentity.rawValue)
        guard signed.isSigned(by: publicIdentity.verifyingKey) else { throw .authenticationFailed }
        let profile = Profile(
            name: try fields.optionalText(Field.name.rawValue, maximumLength: NameCleaning.maximumReceivedByteCount),
            checkedAppData: try fields.optionalData(Field.appData.rawValue, maximumLength: Profile.maximumAppDataLength)
        )
        return Invite(
            id: try fields.uuid(Field.id.rawValue),
            publicIdentity: publicIdentity,
            profile: profile,
            expirationDate: try fields.date(Field.expirationDate.rawValue),
            rawRepresentation: Data(bytes)
        )
    }
}
