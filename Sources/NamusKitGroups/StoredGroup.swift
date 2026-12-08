import Foundation
import NamusKitIdentity
import NamusKitWire

/// How a ``GroupStore`` keeps a group: its history in a file, and its keys in the secret store.
///
/// The file is a format version as an unsigned LEB128 varint (1), then the group's 32-byte identifier, the records that
/// joined in the history's order and then the records still waiting, each list as a count followed by each record's
/// length and bytes, counts and lengths unsigned LEB128 varints. The keys are a format-version byte (1), then the held
/// keys and the keys still waiting, each list as a count followed by each key's rotation identifier and the key, 32
/// bytes each.
enum StoredGroup {
    /// The versions of the stored formats.
    enum Version: UInt8, Sendable {
        /// The first.
        case first = 1
    }

    /// The envelope that labels the file with its version.
    static let envelope = EnvelopeFormat<Version>()

    // MARK: History

    /// The file's bytes for `history`.
    static func encode(_ history: History) -> Data {
        var writer = ByteWriter()
        writer.write(history.groupID.rawRepresentation)
        write(history.orderedRecords.map(\.bytes), to: &writer)
        write(history.pending.map(\.bytes), to: &writer)
        do {
            return try envelope.encode(writer.data, version: .first)
        } catch {
            preconditionFailure("Version 1 fits a LEB128 varint")
        }
    }

    /// The history in a file's bytes.
    ///
    /// - Parameters:
    ///   - data: The file's bytes.
    ///   - groupID: The group the file is named after.
    ///   - maximumPendingCount: The most records that may wait.
    /// - Throws: ``GroupsError/unsupportedVersion`` if a newer version of this kit wrote it, and
    ///   ``GroupsError/malformedStoredData`` if it doesn't parse or holds another group.
    static func decodeHistory(_ data: Data, groupID: GroupID, maximumPendingCount: Int) throws(GroupsError) -> History {
        let contents: VersionedEnvelope<Version>
        do {
            contents = try envelope.decode(data)
        } catch {
            throw .malformedStoredData
        }
        guard case .known(.first, let payload) = contents else { throw .unsupportedVersion }
        var reader = ByteReader(payload)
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
        history.insert(joined.dropFirst(), maximumPendingCount: maximumPendingCount, isTrusted: true)
        history.insert(waiting, maximumPendingCount: maximumPendingCount)
        return history
    }

    // MARK: Keys

    /// The secret's bytes for `keyRing`.
    static func encode(_ keyRing: KeyRing) -> Data {
        var writer = ByteWriter()
        writer.write(Version.first.rawValue)
        let held = keyRing.keys
            .map { EpochKey(rotation: $0.key, key: $0.value) }
            .sorted { $0.rotation < $1.rotation }
        write(held, to: &writer)
        write(keyRing.pending, to: &writer)
        return writer.data
    }

    /// The key ring in a secret's bytes.
    ///
    /// - Throws: ``GroupsError/unsupportedVersion`` if a newer version of this kit wrote it, and
    ///   ``GroupsError/malformedStoredData`` if it doesn't parse.
    static func decodeKeyRing(_ data: Data) throws(GroupsError) -> KeyRing {
        var reader = ByteReader(data)
        do {
            guard try reader.read(UInt8.self) == Version.first.rawValue else { throw GroupsError.unsupportedVersion }
            let held = try readKeys(from: &reader)
            let pending = try readKeys(from: &reader)
            try reader.expectEnd()
            return KeyRing(
                keys: Dictionary(held.map { ($0.rotation, $0.key) }, uniquingKeysWith: { first, _ in first }),
                pending: pending
            )
        } catch GroupsError.unsupportedVersion {
            throw .unsupportedVersion
        } catch {
            throw .malformedStoredData
        }
    }

    // MARK: Lists

    /// Writes the count of `records`, then each one's length and bytes.
    private static func write(_ records: [Data], to writer: inout ByteWriter) {
        writer.writeLEB128(UInt64(records.count))
        for record in records {
            writer.writeLEB128(UInt64(record.count))
            writer.write(record)
        }
    }

    /// Reads a list `write(_:to:)` wrote.
    private static func readRecords(from reader: inout ByteReader) throws -> [Data] {
        let count = try reader.readLEB128(UInt64.self)
        guard count <= UInt64(reader.remainingByteCount) else { throw GroupsError.malformedStoredData }
        var records: [Data] = []
        for _ in 0 ..< count {
            let length = try reader.readLEB128(UInt64.self)
            guard length <= UInt64(reader.remainingByteCount) else { throw GroupsError.malformedStoredData }
            records.append(try reader.readBytes(count: Int(length)))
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
        let count = try reader.readLEB128(UInt64.self)
        guard count <= UInt64(reader.remainingByteCount / 64) else { throw GroupsError.malformedStoredData }
        var keys: [EpochKey] = []
        for _ in 0 ..< count {
            guard let rotation = RecordID(rawRepresentation: try reader.readBytes(count: RecordID.byteCount)) else {
                throw GroupsError.malformedStoredData
            }
            let key = try SecretKey(rawRepresentation: reader.readBytes(count: 32))
            keys.append(EpochKey(rotation: rotation, key: key))
        }
        return keys
    }
}
