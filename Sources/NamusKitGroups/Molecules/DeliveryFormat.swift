import Foundation
import NamusKitIdentity
import NamusKitWire

/// The layout of a delivery: the records of one group's changes, and keys for the epochs its recipient may read,
/// signed by its sender and sealed to its recipient.
///
/// Before sealing: a format-version byte (1), the group's 32-byte identifier, the number of records as an unsigned
/// LEB128 varint, each record as its length in an unsigned LEB128 varint followed by its bytes, then the number of
/// keys as an unsigned LEB128 varint, each key as its rotation record's 32-byte identifier followed by the key's 32
/// bytes. The whole is sealed from the sender's identity to the recipient's with the Identity kit's
/// ``Identity/seal(_:to:authenticating:)``, with the associated data `group-delivery-v1`, so the recipient learns who
/// sent it and nobody else does.
enum DeliveryFormat {
    /// The format version this kit writes and reads.
    static let version: UInt8 = 1
    /// The associated data deliveries are sealed with, so a delivery never opens as another kind of sealed data.
    static let associatedData = Data("group-delivery-v1".utf8)
    /// The most keys one delivery carries.
    static let maximumKeyCount = 256

    /// What a delivery carries.
    struct Contents {
        /// The group.
        let groupID: GroupID
        /// The records' bytes, parents before children.
        let records: [Data]
        /// Keys of epochs, each with the rotation that started it.
        let keys: [EpochKey]
    }

    /// `contents` signed by `sender` and sealed to `recipient`.
    ///
    /// - Throws: The Identity kit's error if CryptoKit can't sign or seal, which isn't expected.
    static func seal(_ contents: Contents, from sender: Identity, to recipient: PublicIdentity) throws -> Delivery {
        let sealed = try sender.seal(encode(contents), to: recipient, authenticating: associatedData)
        return Delivery(recipient: recipient, data: sealed)
    }

    /// What `data`, sealed to `identity`, carries, and who sealed it.
    ///
    /// - Throws: ``GroupsError/authenticationFailed`` if it wasn't sealed to `identity`, was changed, or its sender's
    ///   signature doesn't check out; ``GroupsError/unsupportedVersion`` for another format version; and
    ///   ``GroupsError/malformedData`` if it doesn't parse.
    static func open(
        _ data: Data,
        with identity: Identity
    ) throws(GroupsError) -> (contents: Contents, sender: PublicIdentity) {
        let opened: (message: Data, sender: PublicIdentity)
        do {
            opened = try identity.open(data, authenticating: associatedData)
        } catch .malformedSealedData {
            throw .malformedData
        } catch .unsupportedVersion {
            throw .unsupportedVersion
        } catch {
            throw .authenticationFailed
        }
        return (try decode(opened.message), opened.sender)
    }

    /// The bytes of `contents`, before sealing.
    static func encode(_ contents: Contents) -> Data {
        var writer = ByteWriter()
        writer.write(version)
        writer.write(contents.groupID.rawRepresentation)
        writer.writeLEB128(UInt64(contents.records.count))
        for record in contents.records {
            writeLengthPrefixed(record, to: &writer)
        }
        writer.writeLEB128(UInt64(contents.keys.count))
        for epochKey in contents.keys {
            writer.write(epochKey.rotation.rawRepresentation)
            writer.write(epochKey.key.rawRepresentation)
        }
        return writer.data
    }

    /// The contents in `bytes`.
    ///
    /// - Throws: ``GroupsError/unsupportedVersion`` for another format version, and ``GroupsError/malformedData`` if
    ///   the bytes don't parse, a record is longer than a record may be, or there are too many keys.
    static func decode(_ bytes: Data) throws(GroupsError) -> Contents {
        var reader = ByteReader(bytes)
        do {
            guard try reader.read(UInt8.self) == version else { throw GroupsError.unsupportedVersion }
            let groupID = try GroupID(rawRepresentation: reader.readBytes(count: GroupID.byteCount))
            let recordCount = try reader.readLEB128(UInt64.self)
            // Every record takes at least a byte, so a count beyond what's left is a lie.
            guard recordCount <= UInt64(reader.remainingByteCount) else { throw GroupsError.malformedData }
            var records: [Data] = []
            for _ in 0 ..< recordCount {
                let record = try reader.readBytes(lengthPrefix: .leb128)
                guard record.count <= RecordFormat.maximumByteCount else { throw GroupsError.malformedData }
                records.append(record)
            }
            let keyCount = try reader.readLEB128(UInt64.self)
            guard keyCount <= UInt64(maximumKeyCount) else { throw GroupsError.malformedData }
            var keys: [EpochKey] = []
            for _ in 0 ..< keyCount {
                guard let rotation = RecordID(rawRepresentation: try reader.readBytes(count: RecordID.byteCount)),
                      let key = try? SecretKey(rawRepresentation: reader.readBytes(count: 32)) else {
                    throw GroupsError.malformedData
                }
                keys.append(EpochKey(rotation: rotation, key: key))
            }
            try reader.expectEnd()
            return Contents(groupID: groupID, records: records, keys: keys)
        } catch let error as GroupsError {
            throw error
        } catch {
            throw .malformedData
        }
    }

    /// Writes `bytes` after their length as an unsigned LEB128 varint.
    static func writeLengthPrefixed(_ bytes: Data, to writer: inout ByteWriter) {
        do {
            try writer.write(bytes, lengthPrefix: .leb128)
        } catch {
            preconditionFailure("A LEB128 varint holds any length a Data can have")
        }
    }
}
