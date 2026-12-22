import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitWire

/// A card's bytes: a format version, then the contact's public identity, name and app data as TLV records, each tag
/// and length in LEB128, read by NamusKitWire's ``TLVFields``. Each tag appears at most once; a reader skips fields it
/// doesn't know, so a later version can add some.
extension ContactCard {
    /// The versions of the card's format.
    enum Version: UInt8 {
        /// Fields 1 to 3: the public identity, then the name and the app data when there are any.
        case first = 1
    }

    /// The tags of a card's fields.
    enum Field: UInt64 {
        case publicIdentity = 1
        case name = 2
        case appData = 3
    }

    /// The longest card this kit reads, in bytes: room for the longest name and app data, with every field.
    static let maximumEncodedLength = 4_096
    /// The longest name a card's reader takes, in bytes of UTF-8, before the profile cleans and cuts it.
    static let maximumNameLength = 1_024

    private static let envelope = EnvelopeFormat<Version>()

    /// The card's bytes, for the app to send in a message or show as a QR code of its own. Read them back with
    /// ``init(rawRepresentation:)``.
    public var rawRepresentation: Data {
        var fields = TLVFieldWriter()
        fields.append(Field.publicIdentity.rawValue, publicIdentity.rawRepresentation)
        if let name = profile.name {
            fields.append(Field.name.rawValue, name)
        }
        if let appData = profile.appData {
            fields.append(Field.appData.rawValue, appData)
        }
        do {
            return try Self.envelope.encode(fields.encoded(), version: .first)
        } catch {
            // A one-byte version fits any payload a Data can hold.
            preconditionFailure("A card always encodes")
        }
    }

    /// Reads a card from its ``rawRepresentation``. The name is cleaned like every profile's.
    ///
    /// A card isn't signed: it's the word of whoever passed it on, so show the person as a stranger until they answer.
    ///
    /// - Throws: ``ContactsUIError/malformedCard`` if the bytes don't parse, a field is missing, repeated or too long,
    ///   or the public identity isn't valid; ``ContactsUIError/unsupportedVersion`` if a newer version of the kit made
    ///   them.
    public init(rawRepresentation: some DataProtocol) throws(ContactsUIError) {
        guard rawRepresentation.count <= Self.maximumEncodedLength else { throw .malformedCard }
        let payload: Data
        do {
            guard case .known(.first, let known) = try Self.envelope.decode(rawRepresentation) else {
                throw ContactsUIError.unsupportedVersion
            }
            payload = known
        } catch {
            throw error as? ContactsUIError ?? .malformedCard
        }
        let fields = try TLVFields(decoding: payload, repeats: .never, malformed: ContactsUIError.malformedCard)
        guard let identityBytes = try fields.data(Field.publicIdentity.rawValue),
              let publicIdentity = try? PublicIdentity(rawRepresentation: identityBytes) else {
            throw .malformedCard
        }
        let name = try fields.string(Field.name.rawValue, maximumByteCount: Self.maximumNameLength)
        let appData = try fields.data(Field.appData.rawValue)
        guard let profile = try? Profile(name: name, appData: appData) else {
            throw .malformedCard
        }
        self.init(publicIdentity: publicIdentity, profile: profile)
    }
}
