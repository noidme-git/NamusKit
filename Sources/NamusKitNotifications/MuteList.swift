import CryptoKit
import Foundation
import NamusKitCore
import Synchronization

/// Threads whose notifications the person has muted, each until a date or until they unmute it.
///
/// A ``Notifier`` given the list schedules nothing in a muted thread and shows nothing for one that arrives while the
/// app is in the foreground, and a ``PushContentModifier`` given it delivers a muted thread's pushes quietly. Threads
/// are the ``NotificationContent/threadIdentifier`` of the notifications.
///
/// ```swift
/// let mutes = MuteList(store: UserDefaultsKeyValueStore(suiteName: "group.com.example.app")!)
/// mutes.mute("chat-7", until: .now.addingTimeInterval(8 * 60 * 60))
/// mutes.isMuted("chat-7") // true for eight hours
/// ```
///
/// The list saves each thread's mute under a key of its own, so saving one can't overwrite another's, even when the
/// store reads as empty, as the system's defaults can in a process started before the device's first unlock after a
/// restart. Keys hold a hash of the thread identifier, not the identifier itself; a hash isn't encryption, so give the
/// list a store that encrypts when the identifiers are guessable and private. Give the app and its notification
/// service extension the same store, such as an app group's defaults, to share the list.
public final class MuteList: Sendable {
    private let store: any KeyValueStore
    private let key: String
    private let now: @Sendable () -> Date
    private let log: Log?
    /// Serialises changes to the index, which is read, changed and saved whole.
    private let indexLock = Mutex(())

    /// Creates a list kept in `store`.
    ///
    /// - Parameters:
    ///   - store: Where the mutes are saved.
    ///   - key: The prefix of the keys the mutes are saved under.
    ///   - now: The clock that says whether a mute has ended.
    ///   - log: Where the list notes what it does, without thread identifiers.
    public init(
        store: any KeyValueStore,
        key: String = "notifications.mutes",
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log? = nil
    ) {
        self.store = store
        self.key = key
        self.now = now
        self.log = log
    }

    /// Mutes `thread` until `end`, or until it's unmuted when `end` is `Date.distantFuture`, the default. A date that
    /// has passed unmutes it.
    public func mute(_ thread: String, until end: Date = .distantFuture) {
        guard end > now() else {
            unmute(thread)
            return
        }
        let digest = ThreadDigest(thread)
        indexLock.withLock { _ in
            store.save(Self.encode(end), to: entryKey(for: digest))
            changeIndex { $0.insert(digest) }
        }
        log?.debug("Muted \(redacted: thread)")
    }

    /// Unmutes `thread`. Does nothing when it isn't muted.
    public func unmute(_ thread: String) {
        let digest = ThreadDigest(thread)
        indexLock.withLock { _ in
            store.remove(entryKey(for: digest))
            changeIndex { $0.remove(digest) }
        }
        log?.debug("Unmuted \(redacted: thread)")
    }

    /// Whether `thread` is muted now.
    public func isMuted(_ thread: String) -> Bool {
        muteEnd(for: thread) != nil
    }

    /// When the mute on `thread` ends: `Date.distantFuture` when it lasts until it's unmuted, and nil when the thread
    /// isn't muted.
    public func muteEnd(for thread: String) -> Date? {
        let entryKey = entryKey(for: ThreadDigest(thread))
        guard let end = loadEnd(entryKey) else { return nil }
        guard end <= now() else { return end }
        // Ended: tidy it away, unless it was muted again meanwhile. The index keeps its digest until the next change,
        // which drops it.
        indexLock.withLock { _ in
            if let current = loadEnd(entryKey), current <= now() {
                store.remove(entryKey)
            }
        }
        return nil
    }

    private func loadEnd(_ entryKey: String) -> Date? {
        store.load(entryKey).flatMap(Self.decode)
    }

    /// Unmutes every thread, and removes what the list saved.
    public func removeAll() {
        indexLock.withLock { _ in
            for digest in loadIndex() {
                store.remove(entryKey(for: digest))
            }
            store.remove(indexKey)
        }
        log?.info("Unmuted every thread")
    }

    /// Adds the list's step to a data wipe: it unmutes every thread and removes what the list saved.
    public func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("notification-mutes") { [self] in
            removeAll()
        })
    }

    // MARK: Saving

    /// The key the index of muted threads is saved under, so ``removeAll()`` can find every mute.
    private var indexKey: String {
        "\(key).index"
    }

    private func entryKey(for digest: ThreadDigest) -> String {
        "\(key).\(digest.hex)"
    }

    /// Changes the index and saves it, leaving out threads whose mute is gone. Call it holding the index lock.
    private func changeIndex(_ change: (inout Set<ThreadDigest>) -> Void) {
        var index = loadIndex()
        change(&index)
        index = index.filter { store.load(entryKey(for: $0)) != nil }
        if index.isEmpty {
            store.remove(indexKey)
        } else {
            store.save(Data(index.sorted().flatMap(\.bytes)), to: indexKey)
        }
    }

    private func loadIndex() -> Set<ThreadDigest> {
        guard let data = store.load(indexKey), data.count.isMultiple(of: ThreadDigest.byteCount) else { return [] }
        let bytes = Array(data)
        return Set(stride(from: 0, to: bytes.count, by: ThreadDigest.byteCount).map { start in
            ThreadDigest(bytes: Array(bytes[start ..< start + ThreadDigest.byteCount]))
        })
    }

    /// The format of a saved mute's end.
    private static let formatVersion: UInt8 = 1

    /// A mute's end as saved: a format version, then the seconds since 1970 as a big-endian 64-bit float.
    static func encode(_ end: Date) -> Data {
        var data = Data([formatVersion])
        withUnsafeBytes(of: end.timeIntervalSince1970.bitPattern.bigEndian) { data.append(contentsOf: $0) }
        return data
    }

    /// A saved mute's end, or nil when the data isn't one.
    static func decode(_ data: Data) -> Date? {
        let bytes = Array(data)
        guard bytes.count == 9, bytes[0] == formatVersion else { return nil }
        let bits = bytes[1...].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let seconds = Double(bitPattern: bits)
        guard !seconds.isNaN else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}

/// The first 16 bytes of the SHA-256 hash of a thread identifier: what the list keys a mute by.
struct ThreadDigest: Hashable, Comparable, Sendable {
    static let byteCount = 16

    let bytes: [UInt8]

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The digest of `thread`, in canonical composed form, so equal identifiers hash alike.
    init(_ thread: String) {
        let hash = SHA256.hash(data: Data(thread.precomposedStringWithCanonicalMapping.utf8))
        bytes = Array(hash.prefix(Self.byteCount))
    }

    var hex: String {
        let digits = Array("0123456789abcdef")
        var text = ""
        text.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return text
    }

    static func < (lhs: ThreadDigest, rhs: ThreadDigest) -> Bool {
        lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
    }
}
