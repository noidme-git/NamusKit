import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitWire

/// A card's bytes: a format version, then the contact's public identity, name and app data as TLV records, each tag
/// and length in LEB128. A reader skips fields it doesn't know, so a later version can add some.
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
    private static let records = TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128)

    /// The card's bytes, for the app to send in a message or show as a QR code of its own. Read them back with
    /// ``init(rawRepresentation:)``.
    public var rawRepresentation: Data {
        var fields = [TLVRecord(tag: Field.publicIdentity.rawValue, value: publicIdentity.rawRepresentation)]
        if let name = profile.name {
            fields.append(TLVRecord(tag: Field.name.rawValue, value: Data(name.utf8)))
        }
        if let appData = profile.appData {
            fields.append(TLVRecord(tag: Field.appData.rawValue, value: appData))
        }
        do {
            return try Self.envelope.encode(Self.records.encode(fields), version: .first)
        } catch {
            // A one-byte version, and LEB128 tags and lengths, fit any record a Data can hold.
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
        let records: [TLVRecord]
        do {
            guard case .known(.first, let payload) = try Self.envelope.decode(rawRepresentation) else {
                throw ContactsUIError.unsupportedVersion
            }
            records = try Self.records.decode(payload)
        } catch {
            throw error as? ContactsUIError ?? .malformedCard
        }
        var fields: [UInt64: Data] = [:]
        for record in records {
            guard fields.updateValue(record.value, forKey: record.tag) == nil else { throw .malformedCard }
        }
        guard let identityBytes = fields[Field.publicIdentity.rawValue],
              let publicIdentity = try? PublicIdentity(rawRepresentation: identityBytes) else {
            throw .malformedCard
        }
        let name: String?
        if let nameBytes = fields[Field.name.rawValue] {
            guard nameBytes.count <= Self.maximumNameLength,
                  let text = String(validating: nameBytes, as: UTF8.self) else { throw .malformedCard }
            name = text
        } else {
            name = nil
        }
        guard let profile = try? Profile(name: name, appData: fields[Field.appData.rawValue]) else {
            throw .malformedCard
        }
        self.init(publicIdentity: publicIdentity, profile: profile)
    }
}
