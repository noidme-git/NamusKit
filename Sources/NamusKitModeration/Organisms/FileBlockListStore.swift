import Foundation
import NamusKitCore
import NamusKitWire

/// A block list kept in a file of an app's `FileStore`, on this device only.
///
/// ```swift
/// let files = DiskFileStore(directory: appGroupURL, protection: .completeUntilFirstUserAuthentication)
/// let blocks = BlockList(store: FileBlockListStore(store: files), log: log)
/// ```
///
/// Keep the file in the app group's container, protected until the device's first unlock, as the example does: the app
/// and its extensions can then read it whenever they need to, and an extension reads it with
/// ``BlockList/reader(from:)``, never saving to it.
///
/// The file is its format's version, as Wire's `EnvelopeFormat` writes it, then the ``BlockList/Snapshot`` as JSON. A
/// file a newer version wrote loads as nothing and is never saved over, so going back to an older version of the app
/// loses nothing; saving throws ``ModerationError/storeFailed`` until a wipe removes it. An entry this version doesn't
/// read, such as a person by an identifier it refuses, is left out alone and counted in the log, and the rest of the
/// list loads (see ``BlockList/Snapshot``). A file that has no version, or whose snapshot doesn't parse at all, loads
/// as nothing, and is logged: the list starts with what's blocked since, and its first save replaces the file. Every
/// failure of the file store throws ``ModerationError/storeFailed``, and is logged as it was, so a file that can't be
/// read yet, such as while the device is locked, is never saved over.
public struct FileBlockListStore: BlockListStore {
    /// The versions of the file's format.
    private enum Version: UInt8, Sendable {
        /// The first: the snapshot as JSON.
        case first = 1
    }

    private static let format = EnvelopeFormat<Version>()

    private let store: any FileStore
    private let path: String
    private let log: Log

    /// Creates a store that keeps the list in `store`, at `path`.
    ///
    /// - Parameters:
    ///   - store: Where the file is kept, such as a `DiskFileStore` in the app group's container.
    ///   - path: The file's path in `store`, which nothing else may use; "blocks.json" by default.
    ///   - log: Where the store notes what fails, and a file it leaves untouched, under "moderation.block-file".
    public init(store: any FileStore, path: String = "blocks.json", log: Log = .disabled) {
        self.store = store
        self.path = path
        var log = log
        log.category = "moderation.block-file"
        self.log = log
    }

    /// The snapshot in the file, without the entries this version doesn't read; nil when there's no file, the file is
    /// in a newer format, or it doesn't parse at all.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when the file can't be read, such as while the device is locked.
    public func load() async throws(ModerationError) -> BlockList.Snapshot? {
        guard let data = try read() else { return nil }
        let envelope: VersionedEnvelope<Version>
        do {
            envelope = try Self.format.decode(data)
        } catch {
            log.error("The file has no version: \(error); it reads as empty, and the next save replaces it")
            return nil
        }
        switch envelope {
        case .known(.first, let json):
            let decoded: BlockList.Snapshot.Decoded
            do {
                decoded = try JSONDecoder().decode(BlockList.Snapshot.Decoded.self, from: json)
            } catch {
                log.error("The file doesn't parse: \(error); it reads as empty, and the next save replaces it")
                return nil
            }
            if decoded.leftOutCount > 0 {
                let count = decoded.leftOutCount
                log.warning("Left out \(count) of the file's entries, which this version doesn't read; the rest loads")
            }
            return decoded.snapshot
        case .unknown(let version, _):
            log.notice("The file is in a newer format, version \(version): it reads as empty, and is left untouched")
            return nil
        }
    }

    /// Saves `snapshot` to the file in one step, unless the file is in a newer format.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when the file is in a newer format, or can't be read or saved.
    public func save(_ snapshot: BlockList.Snapshot) async throws(ModerationError) {
        if let data = try read(), case .unknown(let version, _)? = try? Self.format.decode(data) {
            log.warning("Didn't save over the file in a newer format, version \(version)")
            throw .storeFailed
        }
        let bytes: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            bytes = try Self.format.encode(encoder.encode(snapshot), version: .first)
        } catch {
            log.error("Couldn't encode the list: \(error)")
            throw .storeFailed
        }
        do {
            try store.save(bytes, to: path)
        } catch {
            log.error("Couldn't save the file: \(error)")
            throw .storeFailed
        }
    }

    /// Removes the file, whatever its format.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when it can't be removed.
    public func remove() async throws(ModerationError) {
        do {
            try store.remove(path)
        } catch {
            log.error("Couldn't remove the file: \(error)")
            throw .storeFailed
        }
    }

    /// A stream that ends at once: a file has no other device.
    public func remoteChanges() -> AsyncStream<BlockList.Snapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: BlockList.Snapshot.self)
        continuation.finish()
        return stream
    }

    /// The file's bytes, or nil when there's no file.
    private func read() throws(ModerationError) -> Data? {
        do {
            return try store.load(path)
        } catch {
            log.error("Couldn't read the file: \(error)")
            throw .storeFailed
        }
    }
}
