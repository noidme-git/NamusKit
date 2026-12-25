import CryptoKit
import Foundation
import NamusKitCore
import NamusKitSync
import NamusKitWire

// What a relay transport keeps: the event made for each item, until the relays have it, its removal for one
// destination, and its data wipe step.
extension RelayPoolTransport {
    /// Removes the events kept for `destination`'s items, so each is made again when it's next sent, sealed as
    /// `makeEvent` seals it then.
    ///
    /// Call it when the destination's keys change, then the outbox's `Outbox.resend(to:)`. A wrap kept for an item
    /// the relays haven't taken yet is sealed to the old keys; once it's removed, the item is made again as it's
    /// sent, sealed to the new ones.
    ///
    /// ```swift
    /// try await transport.removeKeptEvents(for: contact.id)
    /// await outbox.resend(to: contact.id)
    /// ```
    ///
    /// An event that's being made for one of the destination's items as this is called is sent, but not kept, so a
    /// later try makes it again.
    ///
    /// - Parameter destination: The destination whose items' events to remove.
    /// - Throws: The store's error when they can't be removed; call this again before the outbox sends them.
    public func removeKeptEvents(for destination: String) throws {
        removals[destination, default: 0] += 1
        let removed: Int
        do {
            removed = try journal.removeEntries(for: destination)
        } catch {
            log.error("Couldn't remove the events kept for \(redacted: destination): \(error)")
            throw error
        }
        log.info("Removed \(removed) kept event(s) for \(redacted: destination)")
    }

    /// Adds the transport's step to a data wipe: in the wipe's `erase` phase, it erases every event
    /// kept for an item.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("relay-pool-transport:\(journal.directory)") { try await self.removeAll() })
    }

    /// Erases every event kept for an item.
    ///
    /// - Throws: The store's error when they can't be removed; call this again to remove them.
    func removeAll() throws {
        do {
            try journal.removeAll()
        } catch {
            log.error("Couldn't remove the kept events: \(error)")
            throw error
        }
        log.notice("Removed every kept event")
    }
}

/// The events made for items, each kept in a file of its own under one directory of a file store.
///
/// A file is named after a hash of its item's destination, then a hash of its destination and ID, so one can be
/// read, saved or removed without reading the others, and a destination's files are found by their names alone. A
/// name holds only hashes, never a destination or an ID. A file holds the format's version, then the date the event
/// was made, in whole seconds since 1970, eight bytes big-endian, then the event's JSON.
struct SignedEventJournal: Sendable {
    /// An event kept for an item, and when it was made.
    struct Entry: Sendable, Equatable {
        /// The event, signed.
        let event: Event
        /// When the transport made it: what the entry's retention runs from.
        let madeAt: Date
    }

    /// What a file holds.
    enum Loaded: Sendable {
        /// An entry.
        case entry(Entry)
        /// Bytes that aren't an entry this version reads: damaged, or written by a newer version.
        case unreadable(any Error)
    }

    /// The versions of the file format.
    enum Version: UInt8, Sendable {
        /// The date it was made, then the event's JSON.
        case first = 1
    }

    /// Why a file's bytes aren't an entry.
    enum ReadError: Error, Sendable {
        /// A version this reader doesn't know.
        case newerVersion(UInt64)
    }

    let store: any FileStore
    let directory: String

    /// The entry kept for `item`, `nil` when there's none.
    ///
    /// - Throws: The store's error when the file can't be read now, such as `CoreError.deviceLocked`.
    func load(_ item: Outbox.Item) throws -> Loaded? {
        try load(named: Self.name(for: item))
    }

    /// Keeps `entry` for `item`, in place of what was kept for it.
    ///
    /// - Throws: The store's error, such as `CoreError.outOfSpace`.
    func save(_ entry: Entry, for item: Outbox.Item) throws {
        try store.save(Self.encode(entry), to: path(named: Self.name(for: item)))
    }

    /// Removes what's kept for `item`. Does nothing when there's nothing.
    func remove(_ item: Outbox.Item) throws {
        try store.remove(path(named: Self.name(for: item)))
    }

    /// Removes the entries made before `date`, and the files that aren't entries this version reads.
    ///
    /// - Returns: How many files it removed.
    /// - Throws: The store's error when the directory or a file can't be read or removed.
    func removeEntries(madeBefore date: Date) throws -> Int {
        var removed = 0
        for name in try store.contentsOfDirectory(at: directory) {
            switch try load(named: name) {
            case nil:
                continue
            case .entry(let entry)? where entry.madeAt >= date:
                continue
            case .entry?, .unreadable?:
                try store.remove(path(named: name))
                removed += 1
            }
        }
        return removed
    }

    /// Removes the entries kept for `destination`'s items.
    ///
    /// - Returns: How many it removed.
    /// - Throws: The store's error when the directory can't be read or a file can't be removed.
    func removeEntries(for destination: String) throws -> Int {
        let prefix = Self.prefix(for: destination)
        var removed = 0
        for name in try store.contentsOfDirectory(at: directory) where name.hasPrefix(prefix) {
            try store.remove(path(named: name))
            removed += 1
        }
        return removed
    }

    /// Removes the directory and every entry in it.
    func removeAll() throws {
        try store.remove(directory)
    }

    // MARK: Files

    /// What the file named `name` holds, or `nil` when there's no such file, or it's a directory.
    private func load(named name: String) throws -> Loaded? {
        let data: Data?
        do {
            data = try store.load(path(named: name))
        } catch CoreError.pathConflict {
            return nil
        }
        guard let data else { return nil }
        do {
            return .entry(try Self.decode(data))
        } catch {
            return .unreadable(error)
        }
    }

    private func path(named name: String) -> String {
        directory + "/" + name
    }

    /// The name of the file `item`'s entry is kept in: its destination's prefix, then the hex of a SHA-256 hash of its
    /// destination and ID.
    static func name(for item: Outbox.Item) -> String {
        prefix(for: item.destination) + digest(of: [item.destination, item.id])
    }

    /// What the names of the files kept for `destination`'s items start with: the hex of a SHA-256 hash of the
    /// destination, then a hyphen.
    static func prefix(for destination: String) -> String {
        digest(of: [destination]) + "-"
    }

    /// The hex of a SHA-256 hash of `texts`, each after its length in UTF-8 bytes.
    private static func digest(of texts: [String]) -> String {
        var writer = ByteWriter()
        for text in texts {
            let bytes = Array(text.utf8)
            writer.writeLEB128(UInt64(bytes.count))
            writer.write(bytes)
        }
        return Hex.encode(SHA256.hash(data: writer.data))
    }

    // MARK: Format

    private static let format = EnvelopeFormat<Version>()

    /// `entry` as a file's bytes.
    static func encode(_ entry: Entry) throws -> Data {
        var writer = ByteWriter()
        writer.write(Int64(entry.madeAt.timeIntervalSince1970.rounded(.down)))
        writer.write(Array(entry.event.jsonText.utf8))
        return try format.encode(writer.data, version: .first)
    }

    /// The entry in a file's bytes.
    ///
    /// - Throws: `WireError` for bytes cut short, ``ReadError/newerVersion(_:)`` for a newer version's, and
    ///   ``NostrError`` for an event that isn't one, or isn't authentic.
    static func decode(_ data: Data) throws -> Entry {
        switch try format.decode(data) {
        case .known(.first, let payload):
            var reader = ByteReader(payload)
            let seconds = try reader.read(Int64.self)
            let event = try Event(parsing: reader.readRemainingBytes())
            return Entry(event: event, madeAt: Date(timeIntervalSince1970: TimeInterval(seconds)))
        case .unknown(let version, _):
            throw ReadError.newerVersion(version)
        }
    }
}
