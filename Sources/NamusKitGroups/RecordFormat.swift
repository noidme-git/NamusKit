import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitWire

/// The layout of a record: a format-version byte (1), the author's 64-byte Ed25519 signature, then the fields as TLV
/// records, each tag and length an unsigned LEB128 varint.
///
/// The signature covers the label `group-record-v1`, the version byte and the fields. A record's identifier is the
/// SHA-256 of the label `group-record-id-v1` followed by the record's bytes, signature included.
enum RecordFormat {
    /// The format version this kit writes and reads.
    static let version: UInt8 = 1
    /// What the signature covers first, naming the format.
    static let signatureLabel = Data("group-record-v1".utf8)
    /// What a record's identifier hashes first.
    static let identifierLabel = Data("group-record-id-v1".utf8)
    /// How the fields are laid out.
    static let fieldFormat = TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128)
    /// The length of an Ed25519 signature.
    static let signatureByteCount = 64
    /// The longest record this kit reads, in bytes: room for a creation with the most members.
    static let maximumByteCount = 131_072
    /// The most parents a record may name.
    static let maximumParentCount = 64
    /// The longest name a record may carry, in bytes, before it's cleaned.
    static let maximumNameByteCount = 1_024
    /// The length of a creation record's random nonce, which keeps two groups made alike apart.
    static let nonceByteCount = 16
    /// The length of a public identity in the Identity kit's raw form: a format-version byte, then its two 32-byte
    /// keys.
    static let identityByteCount = 65
    /// The length of a member entry in a creation record: a raw public identity, then a role byte.
    static let memberEntryByteCount = identityByteCount + 1

    /// The tags of a record's fields.
    enum Field: UInt64 {
        case groupID = 1
        case parents = 2
        case author = 3
        case date = 4
        case kind = 5
        case subject = 6
        case role = 7
        case name = 8
        case members = 9
        case nonce = 10
        case epoch = 11
        case commitment = 12
    }

    /// The kinds of records, as their kind byte says.
    enum Kind: UInt8 {
        case create = 1
        case add = 2
        case remove = 3
        case promote = 4
        case demote = 5
        case leave = 6
        case rename = 7
        case rotateKey = 8
    }

    /// The byte a role is written as.
    static func byte(for role: Role) -> UInt8 {
        switch role {
        case .member: 1
        case .admin: 2
        }
    }

    /// The role a byte stands for, or nil for a byte no version writes.
    static func role(for byte: UInt8) -> Role? {
        switch byte {
        case 1: .member
        case 2: .admin
        default: nil
        }
    }

    // MARK: Making records

    /// A record of `body` by `identity`, signed.
    ///
    /// - Parameters:
    ///   - body: What the record does. A creation record takes no group and no parents.
    ///   - groupID: The group, for any record but a creation.
    ///   - parents: The records its author had seen that nothing they'd seen followed.
    ///   - milliseconds: When it's made, in milliseconds since 1970.
    ///   - identity: The author, who signs it.
    /// - Throws: The Identity kit's error if CryptoKit can't sign, which isn't expected.
    static func make(
        _ body: Record.Body,
        in groupID: GroupID?,
        parents: [RecordID],
        milliseconds: Int64,
        signedBy identity: Identity
    ) throws -> Record {
        let fields = Self.fields(
            of: body,
            groupID: groupID,
            parents: parents.sorted(),
            author: identity.fingerprint,
            milliseconds: milliseconds
        )
        let encodedFields: Data
        do {
            encodedFields = try fieldFormat.encode(fields)
        } catch {
            // LEB128 tags and lengths fit any field a Data can hold.
            preconditionFailure("TLV records with LEB128 tags and lengths always encode")
        }
        let signature = try identity.signingKey.signature(for: signedBytes(fields: encodedFields))
        var bytes = Data([version])
        bytes.reserveCapacity(1 + signatureByteCount + encodedFields.count)
        bytes.append(signature.rawRepresentation)
        bytes.append(encodedFields)
        guard let record = try? decode(bytes) else {
            preconditionFailure("A record this kit makes always reads back")
        }
        return record
    }

    /// The fields of a record, in the order they're written.
    private static func fields(
        of body: Record.Body,
        groupID: GroupID?,
        parents: [RecordID],
        author: Fingerprint,
        milliseconds: Int64
    ) -> [TLVRecord] {
        var fields: [TLVRecord] = []
        func add(_ field: Field, _ value: Data) {
            fields.append(TLVRecord(tag: field.rawValue, value: value))
        }
        if let groupID {
            add(.groupID, groupID.rawRepresentation)
            add(.parents, parents.reduce(into: Data()) { $0.append($1.rawRepresentation) })
        }
        add(.author, author.rawRepresentation)
        add(.date, bigEndian(milliseconds))
        switch body {
        case .create(let nonce, let name, let members):
            add(.kind, Data([Kind.create.rawValue]))
            add(.nonce, nonce)
            add(.name, Data(name.utf8))
            add(.members, members.reduce(into: Data()) { entries, member in
                entries.append(member.identity.rawRepresentation)
                entries.append(byte(for: member.role))
            })
        case .add(let identity, let role):
            add(.kind, Data([Kind.add.rawValue]))
            add(.subject, identity.rawRepresentation)
            add(.role, Data([byte(for: role)]))
        case .remove(let target):
            add(.kind, Data([Kind.remove.rawValue]))
            add(.subject, target.rawRepresentation)
        case .promote(let target):
            add(.kind, Data([Kind.promote.rawValue]))
            add(.subject, target.rawRepresentation)
        case .demote(let target):
            add(.kind, Data([Kind.demote.rawValue]))
            add(.subject, target.rawRepresentation)
        case .leave:
            add(.kind, Data([Kind.leave.rawValue]))
        case .rename(let name):
            add(.kind, Data([Kind.rename.rawValue]))
            add(.name, Data(name.utf8))
        case .rotateKey(let epoch, let commitment):
            add(.kind, Data([Kind.rotateKey.rawValue]))
            add(.epoch, bigEndian(epoch))
            add(.commitment, commitment)
        case .unknown(let kind):
            add(.kind, Data([kind]))
        }
        return fields
    }

    /// What a signature covers: the label, the version byte, then the encoded fields.
    private static func signedBytes(fields: Data) -> Data {
        var bytes = signatureLabel
        bytes.append(version)
        bytes.append(fields)
        return bytes
    }

    /// The identifier of a record with these bytes.
    static func identifier(of bytes: Data) -> RecordID {
        var hash = SHA256()
        hash.update(data: identifierLabel)
        hash.update(data: bytes)
        guard let id = RecordID(rawRepresentation: Data(hash.finalize())) else {
            preconditionFailure("SHA-256 digests are 32 bytes")
        }
        return id
    }

    // MARK: Reading records

    /// The record in `bytes`, before its signature is checked.
    ///
    /// - Throws: ``GroupsError/unsupportedVersion`` when the bytes start with another format version, and
    ///   ``GroupsError/malformedData`` when they don't parse, or a field a record of its kind needs is missing or the
    ///   wrong size.
    static func decode(_ bytes: Data) throws(GroupsError) -> Record {
        let bytes = Data(bytes)
        guard bytes.count > 1 + signatureByteCount, bytes.count <= maximumByteCount else { throw .malformedData }
        guard bytes[bytes.startIndex] == version else { throw .unsupportedVersion }
        let encodedFields = Data(bytes.dropFirst(1 + signatureByteCount))
        guard let signature = try? Signature(rawRepresentation: bytes.dropFirst().prefix(signatureByteCount)),
              let records = try? fieldFormat.decode(encodedFields) else {
            throw .malformedData
        }
        let fields = try RecordFields(records)
        let author = try fields.fingerprint(.author)
        let milliseconds = try fields.int64(.date)
        let body = try Self.body(from: fields)
        let id = identifier(of: bytes)
        let groupID: GroupID
        let parents: [RecordID]
        if case .create = body {
            // A creation is its group's first record: its identifier is the group's, so it names neither.
            guard !fields.contains(.groupID), !fields.contains(.parents) else { throw .malformedData }
            groupID = GroupID(id)
            parents = []
            guard body.creationMembers.contains(where: { $0.id == author && $0.role == .admin }) else {
                throw .malformedData
            }
        } else {
            groupID = try fields.groupID(.groupID)
            parents = try fields.parents(.parents)
        }
        return Record(
            id: id,
            bytes: bytes,
            groupID: groupID,
            parents: parents,
            author: author,
            milliseconds: milliseconds,
            body: body,
            signature: signature,
            signedBytes: signedBytes(fields: encodedFields)
        )
    }

    /// What a record's fields say it does.
    private static func body(from fields: RecordFields) throws(GroupsError) -> Record.Body {
        let kindByte = try fields.byte(.kind)
        guard let kind = Kind(rawValue: kindByte) else { return .unknown(kind: kindByte) }
        switch kind {
        case .create: return try creationBody(from: fields)
        case .add: return try additionBody(from: fields)
        case .remove: return .remove(try fields.fingerprint(.subject))
        case .promote: return .promote(try fields.fingerprint(.subject))
        case .demote: return .demote(try fields.fingerprint(.subject))
        case .leave: return .leave
        case .rename: return .rename(try fields.text(.name))
        case .rotateKey: return try rotationBody(from: fields)
        }
    }

    /// A creation's nonce, name and members.
    private static func creationBody(from fields: RecordFields) throws(GroupsError) -> Record.Body {
        let nonce = try fields.data(.nonce)
        guard nonce.count == nonceByteCount else { throw .malformedData }
        return .create(nonce: nonce, name: try fields.text(.name), members: try fields.members(.members))
    }

    /// An addition's identity and role.
    private static func additionBody(from fields: RecordFields) throws(GroupsError) -> Record.Body {
        guard let role = role(for: try fields.byte(.role)) else { throw .malformedData }
        return .add(try fields.publicIdentity(.subject), role)
    }

    /// A rotation's epoch and key commitment.
    private static func rotationBody(from fields: RecordFields) throws(GroupsError) -> Record.Body {
        let epoch = try fields.uint64(.epoch)
        let commitment = try fields.data(.commitment)
        guard epoch > 0, commitment.count == KeyCommitment.byteCount else { throw .malformedData }
        return .rotateKey(epoch: epoch, commitment: commitment)
    }

    /// `value` as big-endian bytes: eight for the 64-bit dates and epochs records carry.
    static func bigEndian<Integer: ExactWidthInteger>(_ value: Integer) -> Data {
        var writer = ByteWriter(capacity: Integer.bitWidth / 8)
        writer.write(value)
        return writer.data
    }
}
