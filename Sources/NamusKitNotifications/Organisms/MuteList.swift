import CryptoKit
import Foundation
import NamusKitCore
import NamusKitWire

/// Threads whose notifications the person has muted, each until a date or until they unmute it, and what a mute does
/// to the notifications in them.
///
/// Threads are the ``NotificationContent/threadIdentifier`` of the notifications. The list's ``MutePolicy`` decides
/// what a mute does to each notification in a muted thread: by default it holds the notification back, lets a
/// time-sensitive one through, and never silences a critical one. A ``Notifier`` given the list follows the policy for
/// what it schedules and for what arrives while the app is in the foreground, and a ``PushContentRewriter`` given it
/// for pushes.
///
/// ```swift
/// let files = DiskFileStore(directory: appGroupURL, protection: .completeUntilFirstUserAuthentication)
/// let mutes = MuteList(store: files)
/// try mutes.mute("chat-7", until: .now.addingTimeInterval(8 * 60 * 60))
/// mutes.isMuted("chat-7") // true for eight hours
/// ```
///
/// Each mute is a file of its own in the list's directory, so saving one can't overwrite another, whichever process
/// saves it, and ``removeAll()`` removes the directory with every mute in it. A file's name is a hash of the thread
/// identifier, not the identifier itself; a hash isn't encryption, so keep the files where only the app can read them
/// when the identifiers are guessable and private. Give the app and its notification service extension the same
/// store, such as one in the app group's container that can be read before the device's first unlock, and the same
/// policy, to share the list.
public final class MuteList: Sendable {
    /// Decides what a mute does to a notification in a muted thread.
    public let policy: MutePolicy

    private let store: any FileStore
    private let directory: String
    private let now: @Sendable () -> Date
    private let log: Log

    /// Creates a list kept in `store`.
    ///
    /// - Parameters:
    ///   - store: Where the mutes are saved, one small file each.
    ///   - directory: The directory in `store` the list keeps its files in, which nothing else may use.
    ///   - policy: What a mute does to a notification in a muted thread; ``MutePolicy/standard`` by default.
    ///   - now: The clock that says whether a mute has ended.
    ///   - log: Where the list notes what it does, under the "notifications.mutes" category: threads muted and
    ///     unmuted, mutes that ended, the effect of a mute on a notification, and mutes it couldn't read or save.
    ///     Thread identifiers are redacted.
    public init(
        store: any FileStore,
        directory: String = "notification-mutes",
        policy: MutePolicy = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "notifications.mutes"
        self.policy = policy
        self.store = store
        self.directory = directory
        self.now = now
        self.log = log
    }

    /// Mutes `thread` until `end`, or until it's unmuted when `end` is `Date.distantFuture`, the default. A date that
    /// has passed unmutes it.
    ///
    /// - Throws: What the store throws when it can't save the mute, such as when the disk is full.
    public func mute(_ thread: String, until end: Date = .distantFuture) throws {
        let date = now()
        guard end > date else {
            log.debug("Unmuting \(redacted: thread) in place of muting it: the end has passed")
            try unmute(thread)
            return
        }
        do {
            try store.save(Self.encode(end), to: path(for: thread))
        } catch {
            log.error("Couldn't mute \(redacted: thread): \(error)")
            throw error
        }
        if end == .distantFuture {
            log.info("Muted \(redacted: thread) until it's unmuted")
        } else {
            log.info("Muted \(redacted: thread) for \(Duration.seconds(end.timeIntervalSince(date)))")
        }
    }

    /// Unmutes `thread`. Does nothing when it isn't muted.
    ///
    /// - Throws: What the store throws when it can't remove the mute.
    public func unmute(_ thread: String) throws {
        do {
            try store.remove(path(for: thread))
        } catch {
            log.error("Couldn't unmute \(redacted: thread): \(error)")
            throw error
        }
        log.info("Unmuted \(redacted: thread)")
    }

    /// Whether `thread` is muted now. A thread whose mute can't be read now, such as before the device's first
    /// unlock with a store protected until then, counts as not muted.
    public func isMuted(_ thread: String) -> Bool {
        muteEnd(for: thread) != nil
    }

    /// When the mute on `thread` ends: `Date.distantFuture` when it lasts until it's unmuted, and nil when the thread
    /// isn't muted, or its mute can't be read now.
    public func muteEnd(for thread: String) -> Date? {
        let path = path(for: thread)
        guard let end = loadEnd(path) else { return nil }
        guard end <= now() else { return end }
        // Ended: tidy its own file away, unless it was muted again meanwhile.
        if let current = loadEnd(path), current <= now() {
            do {
                try store.remove(path)
                log.debug("Tidied away the ended mute on \(redacted: thread)")
            } catch {
                log.warning("Couldn't tidy away the ended mute on \(redacted: thread): \(error)")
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

    /// Unmutes every thread, and removes what the list saved.
    ///
    /// - Throws: What the store throws when it can't remove the list's directory; some threads may stay muted.
    public func removeAll() throws {
        do {
            try store.remove(directory)
        } catch {
            log.error("Couldn't unmute every thread: \(error)")
            throw error
        }
        log.info("Unmuted every thread")
    }

    /// Adds the list's step to a data wipe: it unmutes every thread and removes what the list saved. When it can't,
    /// it throws, so the wipe stays pending and runs it again.
    public func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("notification-mutes") { [self] in
            try removeAll()
        })
    }

    // MARK: Reading

    /// The mute on `content`'s thread now, if there's one: what it does to the content, and when it ends.
    func activeMute(on content: NotificationContent) -> (effect: MutePolicy.Effect, end: Date)? {
        guard let thread = content.threadIdentifier, let end = muteEnd(for: thread) else { return nil }
        let effect = policy.effect(on: content)
        log.debug("The mute on \(redacted: thread) decides: \(public: String(describing: effect))")
        return (effect, end)
    }

    private func loadEnd(_ path: String) -> Date? {
        let data: Data?
        do {
            data = try store.load(path)
        } catch {
            log.warning("Couldn't read a mute, so its thread counts as not muted: \(error)")
            return nil
        }
        guard let data else { return nil }
        guard let end = Self.decode(data) else {
            log.warning("Couldn't decode a mute, so its thread counts as not muted")
            return nil
        }
        return end
    }

    // MARK: Saving

    /// The file a thread's mute is saved in: named by the hex of the first 16 bytes of the SHA-256 hash of the thread
    /// identifier, in canonical composed form, so equal identifiers name the same file.
    func path(for thread: String) -> String {
        let hash = SHA256.hash(data: Data(thread.precomposedStringWithCanonicalMapping.utf8))
        return "\(directory)/\(Hex.encode(hash.prefix(16)))"
    }

    /// The versions of the format a mute's end is saved in.
    private enum FormatVersion: UInt8 {
        /// The seconds since 1970, as the bits of a big-endian 64-bit float.
        case first = 1
    }

    private static let format = EnvelopeFormat<FormatVersion>()

    /// A mute's end as saved.
    static func encode(_ end: Date) -> Data {
        var payload = ByteWriter(capacity: 8)
        payload.write(end.timeIntervalSince1970.bitPattern)
        // A one-byte version number is always in range, so encoding can't fail.
        return (try? format.encode(payload.data, version: .first)) ?? Data()
    }

    /// A saved mute's end, or nil when the data isn't one.
    static func decode(_ data: Data) -> Date? {
        guard case .known(.first, let payload)? = try? format.decode(data) else { return nil }
        var reader = ByteReader(payload)
        guard let bits = try? reader.read(UInt64.self), reader.isAtEnd else { return nil }
        let seconds = Double(bitPattern: bits)
        guard !seconds.isNaN else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}
