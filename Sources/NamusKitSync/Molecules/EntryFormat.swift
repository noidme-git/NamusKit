import Foundation
import NamusKitWire

/// How an entry is saved: a versioned record of the item and of how far it has got.
///
/// Version 2 holds, in order: the item's ID, destination and payload, each after its LEB128 length; its priority as
/// one byte; its expiration date; its replacement key; the entry's sequence as LEB128; when it was added; its state
/// as one byte; its attempts as LEB128; when a transport that keeps items took it; when one that doesn't took it; and
/// a byte of flags. A date is a byte saying whether it's there, then its seconds since 1970 as the bits of a
/// big-endian double; when it was added is always there, so it has no such byte. The replacement key is a byte saying
/// whether it's there, then its LEB128 length and its UTF-8. The flags say, from the lowest bit, whether the one extra
/// copy after the redelivery delay has gone, whether the app asked for another copy, and whether the entry was added
/// before the outbox loaded what earlier runs saved. Version 1, written before items had replacement keys, holds the
/// same without the key, and its flags have only the first two.
enum EntryFormat {
    /// The versions of the record. A newer app may write one this code doesn't know; it's left for that app to read.
    enum Version: UInt8 {
        /// Without the item's replacement key; read, never written.
        case first = 1
        /// With the item's replacement key; what ``EntryFormat/encode(_:)`` writes.
        case second = 2
    }

    /// What a saved record holds.
    enum Content: Sendable {
        /// An entry this code can read.
        case entry(Entry)
        /// A record written in a newer version than this code knows.
        case newerVersion(UInt64)
    }

    private static let envelope = EnvelopeFormat<Version>()

    private static let redeliveredFlag: UInt8 = 1 << 0
    private static let resendRequestedFlag: UInt8 = 1 << 1
    private static let addedBeforeLoadingFlag: UInt8 = 1 << 2

    /// The flags a record of `version` can hold.
    private static func knownFlags(in version: Version) -> UInt8 {
        switch version {
        case .first: redeliveredFlag | resendRequestedFlag
        case .second: redeliveredFlag | resendRequestedFlag | addedBeforeLoadingFlag
        }
    }

    /// The record of `entry`.
    ///
    /// - Throws: `WireError.valueOutOfRange` for an entry in a state that's never saved: one that has left the
    ///   outbox.
    static func encode(_ entry: Entry) throws(WireError) -> Data {
        var writer = ByteWriter(capacity: entry.item.payload.count + 128)
        try writer.write(entry.item.id, lengthPrefix: .leb128)
        try writer.write(entry.item.destination, lengthPrefix: .leb128)
        try writer.write(entry.item.payload, lengthPrefix: .leb128)
        writer.write(Self.code(of: entry.item.priority))
        writeOptionalDate(entry.item.expirationDate, to: &writer)
        try writeOptionalString(entry.item.replacementKey, to: &writer)
        writer.writeLEB128(entry.sequence)
        writeDate(entry.addedAt, to: &writer)
        let stateCode = try Self.code(of: entry.state)
        writer.write(stateCode)
        writer.writeLEB128(UInt64(max(0, entry.attempts)))
        writeOptionalDate(entry.heldSince, to: &writer)
        writeOptionalDate(entry.handedOverAt, to: &writer)
        var flags: UInt8 = 0
        if entry.isRedelivered { flags |= redeliveredFlag }
        if entry.isResendRequested { flags |= resendRequestedFlag }
        if entry.isAddedBeforeLoading { flags |= addedBeforeLoadingFlag }
        writer.write(flags)
        return try envelope.encode(writer.data, version: .second)
    }

    /// What the record `data` holds.
    ///
    /// - Throws: A `WireError` for a record that can't be read: cut short, with bytes left over, or with a value no
    ///   encoder writes.
    static func decode(_ data: Data) throws(WireError) -> Content {
        switch try envelope.decode(data) {
        case .unknown(let version, _):
            return .newerVersion(version)
        case .known(let version, let payload):
            var reader = ByteReader(payload)
            let id = try reader.readString(lengthPrefix: .leb128)
            let destination = try reader.readString(lengthPrefix: .leb128)
            let body = try reader.readBytes(lengthPrefix: .leb128)
            let priority = try Self.priority(for: reader.read(UInt8.self))
            let expirationDate = try readOptionalDate(from: &reader)
            let replacementKey = try version == .second ? readOptionalString(from: &reader) : nil
            let sequence = try reader.readLEB128(UInt64.self)
            let addedAt = try readDate(from: &reader)
            let state = try Self.state(for: reader.read(UInt8.self))
            let attempts = try reader.readLEB128(UInt64.self)
            let heldSince = try readOptionalDate(from: &reader)
            let handedOverAt = try readOptionalDate(from: &reader)
            let flags = try reader.read(UInt8.self)
            try reader.expectEnd()
            guard flags & ~knownFlags(in: version) == 0, let attemptCount = Int(exactly: attempts) else {
                throw .valueOutOfRange
            }
            var entry = Entry(
                item: Outbox.Item(
                    id: id,
                    destination: destination,
                    payload: body,
                    priority: priority,
                    expirationDate: expirationDate,
                    replacementKey: replacementKey
                ),
                sequence: sequence,
                addedAt: addedAt
            )
            entry.state = state
            entry.attempts = attemptCount
            entry.heldSince = heldSince
            entry.handedOverAt = handedOverAt
            entry.isRedelivered = flags & redeliveredFlag != 0
            entry.isResendRequested = flags & resendRequestedFlag != 0
            entry.isAddedBeforeLoading = flags & addedBeforeLoadingFlag != 0
            guard state != .accepted || heldSince != nil || handedOverAt != nil else {
                // An accepted entry says which kind of transport took it.
                throw .valueOutOfRange
            }
            return .entry(entry)
        }
    }

    // MARK: Fields

    private static func code(of priority: Outbox.Priority) -> UInt8 {
        switch priority {
        case .low: 0
        case .normal: 1
        case .high: 2
        }
    }

    private static func priority(for code: UInt8) throws(WireError) -> Outbox.Priority {
        switch code {
        case 0: .low
        case 1: .normal
        case 2: .high
        default: throw .valueOutOfRange
        }
    }

    private static func code(of state: DeliveryState) throws(WireError) -> UInt8 {
        switch state {
        case .queued: 0
        case .sending: 1
        case .accepted: 2
        case .failed, .delivered, .read: throw .valueOutOfRange
        }
    }

    private static func state(for code: UInt8) throws(WireError) -> DeliveryState {
        switch code {
        case 0: .queued
        case 1: .sending
        case 2: .accepted
        default: throw .valueOutOfRange
        }
    }

    private static func writeDate(_ date: Date, to writer: inout ByteWriter) {
        writer.write(date.timeIntervalSince1970.bitPattern)
    }

    private static func writeOptionalDate(_ date: Date?, to writer: inout ByteWriter) {
        guard let date else {
            writer.write(UInt8(0))
            return
        }
        writer.write(UInt8(1))
        writeDate(date, to: &writer)
    }

    private static func writeOptionalString(_ string: String?, to writer: inout ByteWriter) throws(WireError) {
        guard let string else {
            writer.write(UInt8(0))
            return
        }
        writer.write(UInt8(1))
        try writer.write(string, lengthPrefix: .leb128)
    }

    private static func readOptionalString(from reader: inout ByteReader) throws(WireError) -> String? {
        switch try reader.read(UInt8.self) {
        case 0: return nil
        case 1: return try reader.readString(lengthPrefix: .leb128)
        default: throw .valueOutOfRange
        }
    }

    private static func readDate(from reader: inout ByteReader) throws(WireError) -> Date {
        let seconds = Double(bitPattern: try reader.read(UInt64.self))
        guard seconds.isFinite else { throw .valueOutOfRange }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func readOptionalDate(from reader: inout ByteReader) throws(WireError) -> Date? {
        switch try reader.read(UInt8.self) {
        case 0: return nil
        case 1: return try readDate(from: &reader)
        default: throw .valueOutOfRange
        }
    }
}
