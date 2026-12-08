import CryptoKit
import Foundation
import NamusKitCore
import Synchronization

/// Threads whose notifications the person has muted, each until a date or until they unmute it, and what a mute does
/// to the notifications in them.
///
/// Threads are the ``NotificationContent/threadIdentifier`` of the notifications. The list's ``MutePolicy`` decides
/// what a mute does to each notification in a muted thread: by default it holds the notification back, lets a
/// time-sensitive one through, and never silences a critical one. A ``Notifier`` given the list follows the policy for
/// what it schedules and for what arrives while the app is in the foreground, and a ``PushContentModifier`` given it
/// for pushes.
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
/// service extension the same store, such as an app group's defaults, and the same policy, to share the list.
public final class MuteList: Sendable {
    /// Decides what a mute does to a notification in a muted thread.
    public let policy: MutePolicy

    private let store: any KeyValueStore
    private let key: String
    private let now: @Sendable () -> Date
    private let log: Log
    /// Serialises changes to the index, which is read, changed and saved whole.
    private let indexLock = Mutex(())

    /// Creates a list kept in `store`.
    ///
    /// - Parameters:
    ///   - store: Where the mutes are saved.
    ///   - key: The prefix of the keys the mutes are saved under.
    ///   - policy: What a mute does to a notification in a muted thread; ``MutePolicy/standard`` by default.
    ///   - now: The clock that says whether a mute has ended.
    ///   - log: Where the list notes what it does, with thread identifiers redacted.
    public init(
        store: any KeyValueStore,
        key: String = "notifications.mutes",
        policy: MutePolicy = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "notification-mutes"
        self.policy = policy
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
        log.debug("Muted \(redacted: thread)")
    }

    /// Unmutes `thread`. Does nothing when it isn't muted.
    public func unmute(_ thread: String) {
        let digest = ThreadDigest(thread)
        indexLock.withLock { _ in
            store.remove(entryKey(for: digest))
            changeIndex { $0.remove(digest) }
        }
        log.debug("Unmuted \(redacted: thread)")
    }

    /// Whether `thread` is muted now.
    public func isMuted(_ thread: String) -> Bool {
        muteEnd(for: thread) != nil
    }

    /// When the mute on `thread` ends: `Date.distantFuture` when it lasts until it's unmuted, and nil when the thread
    /// isn't muted.
    public func muteEnd(for thread: String) -> Date? {
        let digest = ThreadDigest(thread)
        let entryKey = entryKey(for: digest)
        guard let end = loadEnd(entryKey) else { return nil }
        guard end <= now() else { return end }
        // Ended: tidy it away, unless it was muted again meanwhile. It was read, so the store can be read now, and
        // the index can be changed without losing the others.
        indexLock.withLock { _ in
            if let current = loadEnd(entryKey), current <= now() {
                store.remove(entryKey)
                changeIndex { $0.remove(digest) }
            }
        }
        return nil
    }

    /// What the mutes do now to a notification with `content`: ``MutePolicy/Effect/deliver`` when its thread isn't
    /// muted, and otherwise what the ``policy`` decides.
    ///
    /// Use it for what the app shows or plays itself, such as an in-app banner, so the app treats a mute as its
    /// notifications do.
    public func effect(on content: NotificationContent) -> MutePolicy.Effect {
        activeMute(on: content)?.effect ?? .deliver
    }

    /// The mute on `content`'s thread now, if there's one: what it does to the content, and when it ends.
    func activeMute(on content: NotificationContent) -> (effect: MutePolicy.Effect, end: Date)? {
        guard let thread = content.threadIdentifier, let end = muteEnd(for: thread) else { return nil }
        return (policy.effect(on: content), end)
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
        log.info("Unmuted every thread")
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

    /// Changes the index and saves it. Call it holding the index lock.
    ///
    /// The index only lets ``removeAll()`` find every mute: a store that reads as empty can lose digests from it, but
    /// never a mute.
    private func changeIndex(_ change: (inout Set<ThreadDigest>) -> Void) {
        let saved = store.load(indexKey)
        var index = saved.map(Self.digests) ?? []
        change(&index)
        if !index.isEmpty {
            store.save(Data(index.sorted().flatMap(\.bytes)), to: indexKey)
        } else if saved != nil {
            // Only an index that was read is removed: one the store hid stays.
            store.remove(indexKey)
        }
    }

    private func loadIndex() -> Set<ThreadDigest> {
        store.load(indexKey).map(Self.digests) ?? []
    }

    /// The digests saved in an index; none when the data isn't an index.
    private static func digests(in data: Data) -> Set<ThreadDigest> {
        guard data.count.isMultiple(of: ThreadDigest.byteCount) else { return [] }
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
