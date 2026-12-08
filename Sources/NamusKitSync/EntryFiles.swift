import CryptoKit
import Foundation
import NamusKitCore
import NamusKitWire

/// Keeps each entry in a file of its own under one directory of a file store.
///
/// A file is named after a hash of its item's destination and ID, so one entry can be saved, replaced or removed
/// without reading the others, even before the outbox has loaded them: a receipt or a cancellation that comes first
/// removes the saved copy, and it never comes back.
struct EntryFiles: Sendable {
    /// One file the directory holds, and what's in it.
    struct File: Sendable {
        /// The file's name in the directory.
        let name: String
        /// What the file holds.
        let content: Content
    }

    /// What a file holds.
    enum Content: Sendable {
        /// An entry, saved by this version or an earlier one.
        case entry(Entry)
        /// A record a newer version wrote, left for it.
        case newerVersion(UInt64)
        /// Bytes that aren't a record: cut short or damaged.
        case unreadable(WireError)
    }

    let store: any FileStore
    let directory: String

    /// The name of the file `key`'s entry is saved in: the hex of a SHA-256 hash of its destination and ID.
    static func name(for key: Key) -> String {
        var writer = ByteWriter()
        for text in [key.destination, key.id] {
            let bytes = Array(text.utf8)
            writer.writeLEB128(UInt64(bytes.count))
            writer.write(bytes)
        }
        return Hex.encode(SHA256.hash(data: writer.data))
    }

    /// The path of the file `key`'s entry is saved in.
    func path(for key: Key) -> String {
        path(named: Self.name(for: key))
    }

    /// Saves `entry`, replacing what was saved for its item.
    ///
    /// - Throws: `WireError` when the entry can't be encoded, or the store's error, such as `CoreError.outOfSpace`.
    func save(_ entry: Entry) throws {
        try store.save(EntryFormat.encode(entry), to: path(for: entry.key))
    }

    /// Removes what was saved for `key`'s item. Does nothing when there's nothing.
    func remove(_ key: Key) throws {
        try store.remove(path(for: key))
    }

    /// Removes the file named `name`.
    func remove(named name: String) throws {
        try store.remove(path(named: name))
    }

    /// Every file in the directory, in name order. A name that's a directory instead is skipped.
    ///
    /// - Throws: The store's error when the directory or a file can't be read, such as `CoreError.locked` while the
    ///   device is locked.
    func loadAll() throws -> [File] {
        var files: [File] = []
        for name in try store.contents(of: directory) {
            let data: Data?
            do {
                data = try store.load(path(named: name))
            } catch CoreError.pathConflict {
                continue
            }
            guard let data else { continue }
            do throws(WireError) {
                switch try EntryFormat.decode(data) {
                case .entry(let entry): files.append(File(name: name, content: .entry(entry)))
                case .newerVersion(let version): files.append(File(name: name, content: .newerVersion(version)))
                }
            } catch {
                files.append(File(name: name, content: .unreadable(error)))
            }
        }
        return files
    }

    /// Removes the directory and every file in it.
    func removeAll() throws {
        try store.remove(directory)
    }

    private func path(named name: String) -> String {
        directory.isEmpty ? name : directory + "/" + name
    }
}
