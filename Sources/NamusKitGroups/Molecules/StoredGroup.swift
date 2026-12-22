import Foundation
import NamusKitIdentity
import NamusKitWire

/// How a ``GroupStore`` keeps a group: its history in a file, and its keys in the secret store.
///
/// Both start with Wire's versioned envelope: the format version as an unsigned LEB128 varint (1). Counts and lengths
/// are unsigned LEB128 varints. The file then holds the group's 32-byte identifier, the records that joined in the
/// history's order and then the records still waiting, each list a count followed by each record's length and bytes.
/// The keys then hold four lists, each a count followed by its entries: the held keys (a rotation identifier and the
/// key, 32 bytes each), the keys still waiting (the same), when the store learned of each rotation, and each record
/// that took a member out, in effect (a record identifier and milliseconds since 1970 as eight big-endian bytes), and
/// the keys it dropped (a rotation identifier and the key's 16-byte ``KeyID``).
enum StoredGroup {
    /// The versions of the stored formats.
    enum Version: UInt8, Sendable {
        /// The first.
        case first = 1
    }

    /// The envelope that labels both stored formats with their version.
    static let envelope = EnvelopeFormat<Version>()

    // MARK: History

    /// The file's bytes for `history`.
    static func encode(_ history: History) -> Data {
        var writer = ByteWriter()
        writer.write(history.groupID.rawRepresentation)
        write(history.orderedRecords.map(\.bytes), to: &writer)
        write(history.pending.map(\.bytes), to: &writer)
        return seal(writer.data)
    }

    /// The history in a file's bytes.
    ///
    /// - Parameters:
    ///   - data: The file's bytes.
    ///   - groupID: The group the file is named after.
    ///   - waitingLimit: How many records may wait.
    /// - Throws: ``GroupsError/unsupportedVersion`` if a newer version of this kit wrote it, and
    ///   ``GroupsError/malformedStoredData`` if it doesn't parse or holds another group.
    static func decodeHistory(_ data: Data, groupID: GroupID, waitingLimit: WaitingLimit) throws(GroupsError)
        -> History {
        var reader = try open(data)
        let joined: [Record]
        let waiting: [Record]
        do {
            let storedID = try GroupID(rawRepresentation: reader.readBytes(count: GroupID.byteCount))
            guard storedID == groupID else { throw GroupsError.malformedStoredData }
            joined = try readRecords(from: &reader).map { try RecordFormat.decode($0) }
            // A waiting record that doesn't parse is dropped: it would never join.
            waiting = try readRecords(from: &reader).compactMap { try? RecordFormat.decode($0) }
            try reader.expectEnd()
        } catch {
            throw .malformedStoredData
        }
        guard let genesis = joined.first, genesis.id == RecordID(groupID),
              var history = try? History(genesis: genesis) else {
            throw .malformedStoredData
        }
        history.insert(joined.dropFirst(), waitingLimit: waitingLimit, isTrusted: true)
        history.insert(waiting, waitingLimit: waitingLimit)
        return history
    }

    // MARK: Keys

    /// The secret's bytes for `keyRing`.
    static func encode(_ keyRing: KeyRing) -> Data {
        var writer = ByteWriter()
        let held = keyRing.keys
            .map { EpochKey(rotation: $0.key, key: $0.value) }
            .sorted { $0.rotation < $1.rotation }
        write(held, to: &writer)
        write(keyRing.pending, to: &writer)
        writer.writeLEB128(UInt64(keyRing.learned.count))
        for (rotation, milliseconds) in keyRing.learned.sorted(by: { $0.key < $1.key }) {
            writer.write(rotation.rawRepresentation)
            writer.write(milliseconds)
        }
        writer.writeLEB128(UInt64(keyRing.dropped.count))
        for (rotation, keyID) in keyRing.dropped.sorted(by: { $0.key < $1.key }) {
            writer.write(rotation.rawRepresentation)
            writer.write(keyID.rawRepresentation)
        }
        return seal(writer.data)
    }

    /// The key ring in a secret's bytes.
    ///
    /// - Throws: ``GroupsError/unsupportedVersion`` if a newer version of this kit wrote it, and
    ///   ``GroupsError/malformedStoredData`` if it doesn't parse.
    static func decodeKeyRing(_ data: Data) throws(GroupsError) -> KeyRing {
        var reader = try open(data)
        do {
            let held = try readKeys(from: &reader)
            let pending = try readKeys(from: &reader)
            var learned: [RecordID: Int64] = [:]
            for _ in 0 ..< (try readCount(from: &reader, entryByteCount: RecordID.byteCount + 8)) {
                let rotation = try readRotation(from: &reader)
                learned[rotation] = try reader.read(Int64.self)
            }
            var dropped: [RecordID: KeyID] = [:]
            for _ in 0 ..< (try readCount(from: &reader, entryByteCount: RecordID.byteCount + KeyID.byteCount)) {
                let rotation = try readRotation(from: &reader)
                guard let keyID = KeyID(rawRepresentation: try reader.readBytes(count: KeyID.byteCount)) else {
                    throw GroupsError.malformedStoredData
                }
                dropped[rotation] = keyID
            }
            try reader.expectEnd()
            return KeyRing(
                keys: Dictionary(held.map { ($0.rotation, $0.key) }, uniquingKeysWith: { first, _ in first }),
                pending: pending,
                learned: learned,
                dropped: dropped
            )
        } catch {
            throw .malformedStoredData
        }
    }

    // MARK: Envelope

    /// `payload` in the envelope of the current version.
    private static func seal(_ payload: Data) -> Data {
        do {
            return try envelope.encode(payload, version: .first)
        } catch {
            preconditionFailure("Version 1 fits a LEB128 varint")
        }
    }

    /// A reader of the payload in `data`'s envelope.
    ///
    /// - Throws: ``GroupsError/unsupportedVersion`` for a version this kit doesn't read, and
    ///   ``GroupsError/malformedStoredData`` when there's no envelope.
    private static func open(_ data: Data) throws(GroupsError) -> ByteReader {
        let contents: VersionedEnvelope<Version>
        do {
            contents = try envelope.decode(data)
        } catch {
            throw .malformedStoredData
        }
        guard case .known(.first, let payload) = contents else { throw .unsupportedVersion }
        return ByteReader(payload)
    }

    // MARK: Lists

    /// Writes the count of `records`, then each one's length and bytes.
    private static func write(_ records: [Data], to writer: inout ByteWriter) {
        writer.writeLEB128(UInt64(records.count))
        for record in records {
            DeliveryFormat.writeLengthPrefixed(record, to: &writer)
        }
    }

    /// Reads a list `write(_:to:)` wrote.
    private static func readRecords(from reader: inout ByteReader) throws -> [Data] {
        let count = try readCount(from: &reader, entryByteCount: 1)
        var records: [Data] = []
        for _ in 0 ..< count {
            records.append(try reader.readBytes(lengthPrefix: .leb128))
        }
        return records
    }

    /// Writes the count of `keys`, then each one's rotation identifier and key, in order.
    private static func write(_ keys: [EpochKey], to writer: inout ByteWriter) {
        writer.writeLEB128(UInt64(keys.count))
        for epochKey in keys {
            writer.write(epochKey.rotation.rawRepresentation)
            writer.write(epochKey.key.rawRepresentation)
        }
    }

    /// Reads a list `write(_:to:)` wrote.
    private static func readKeys(from reader: inout ByteReader) throws -> [EpochKey] {
        var keys: [EpochKey] = []
        for _ in 0 ..< (try readCount(from: &reader, entryByteCount: RecordID.byteCount + 32)) {
            let rotation = try readRotation(from: &reader)
            let key = try SecretKey(rawRepresentation: reader.readBytes(count: 32))
            keys.append(EpochKey(rotation: rotation, key: key))
        }
        return keys
    }

    /// A list's count, which can't promise more entries of `entryByteCount` bytes than are left.
    private static func readCount(from reader: inout ByteReader, entryByteCount: Int) throws -> Int {
        let count = try reader.readLEB128(UInt64.self)
        guard count <= UInt64(reader.remainingByteCount / entryByteCount) else { throw GroupsError.malformedStoredData }
        return Int(count)
    }

    /// A rotation's 32-byte record identifier.
    private static func readRotation(from reader: inout ByteReader) throws -> RecordID {
        guard let rotation = RecordID(rawRepresentation: try reader.readBytes(count: RecordID.byteCount)) else {
            throw GroupsError.malformedStoredData
        }
        return rotation
    }
}
