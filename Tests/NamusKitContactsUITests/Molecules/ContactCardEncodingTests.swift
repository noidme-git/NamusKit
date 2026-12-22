import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitContactsUI

@Suite("A contact card's bytes")
struct ContactCardEncodingTests {
    let ada = Cast.ada.publicIdentity

    /// The bytes of a card with `fields`, under `version`.
    func bytes(_ fields: [TLVRecord], version: UInt8 = 1) throws -> Data {
        let records = try TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128).encode(fields)
        return Data([version]) + records
    }

    @Test("A card reads back as it was: identity, name and app data", arguments: [
        try Profile(name: "Ada Lovelace", appData: Data([1, 2, 3])),
        Profile(name: "Ada"),
        Profile()
    ])
    func roundTrip(_ profile: Profile) throws {
        let card = ContactCard(publicIdentity: ada, profile: profile)
        let read = try ContactCard(rawRepresentation: card.rawRepresentation)
        #expect(read == card)
        #expect(read.id == Cast.ada.id)
    }

    @Test("The bytes start with the format version, then the identity's record")
    func layout() {
        let bytes = ContactCard(publicIdentity: ada, profile: Profile()).rawRepresentation
        #expect(bytes.first == 1)
        #expect(bytes.dropFirst().first == UInt8(ContactCard.Field.publicIdentity.rawValue))
        #expect(bytes.count == 1 + 2 + ada.rawRepresentation.count)
    }

    @Test("A name that arrives is cleaned like every profile's")
    func cleansName() throws {
        let fields = [
            TLVRecord(tag: 1, value: ada.rawRepresentation),
            TLVRecord(tag: 2, value: Data("  Ada \u{202E}Lovelace ".utf8))
        ]
        #expect(try ContactCard(rawRepresentation: bytes(fields)).profile.name == "Ada Lovelace")
    }

    @Test("Fields a later version adds are skipped")
    func skipsUnknownFields() throws {
        let fields = [TLVRecord(tag: 1, value: ada.rawRepresentation), TLVRecord(tag: 99, value: Data([7]))]
        #expect(try ContactCard(rawRepresentation: bytes(fields)).publicIdentity == ada)
    }

    @Test("A newer format version is reported as such")
    func newerVersion() throws {
        let fields = [TLVRecord(tag: 1, value: ada.rawRepresentation)]
        #expect(throws: ContactsUIError.unsupportedVersion) {
            try ContactCard(rawRepresentation: bytes(fields, version: 2))
        }
    }

    @Test("Damaged bytes are refused", arguments: [
        "empty", "cut short", "no identity", "a bad identity", "a field twice", "an unknown field twice",
        "a name not UTF-8", "too long"
    ])
    func malformed(_ damage: String) throws {
        let identity = TLVRecord(tag: 1, value: ada.rawRepresentation)
        let damaged: Data = switch damage {
        case "empty": Data()
        case "cut short": ContactCard(publicIdentity: ada, profile: Profile(name: "Ada")).rawRepresentation.dropLast()
        case "no identity": try bytes([TLVRecord(tag: 2, value: Data("Ada".utf8))])
        case "a bad identity": try bytes([TLVRecord(tag: 1, value: Data([1, 2, 3]))])
        case "a field twice": try bytes([identity, identity])
        case "an unknown field twice":
            try bytes([identity, TLVRecord(tag: 99, value: Data()), TLVRecord(tag: 99, value: Data())])
        case "a name not UTF-8": try bytes([identity, TLVRecord(tag: 2, value: Data([0xFF, 0xFE]))])
        default: try bytes([identity, TLVRecord(tag: 3, value: Data(count: ContactCard.maximumEncodedLength))])
        }
        #expect(throws: ContactsUIError.malformedCard) { try ContactCard(rawRepresentation: damaged) }
    }

    @Test("App data longer than a profile holds is refused")
    func appDataTooLong() throws {
        let fields = [
            TLVRecord(tag: 1, value: ada.rawRepresentation),
            TLVRecord(tag: 3, value: Data(count: Profile.maximumAppDataLength + 1))
        ]
        #expect(throws: ContactsUIError.malformedCard) { try ContactCard(rawRepresentation: bytes(fields)) }
    }
}
