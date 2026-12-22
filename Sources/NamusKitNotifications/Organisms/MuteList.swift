import CryptoKit
import Foundation
import NamusKitCore
import NamusKitWire

/// The threads and the people whose notifications the person has muted, each for a while or until they unmute it, and
/// what a mute does to the notifications it covers.
///
/// Threads are the ``NotificationContent/threadIdentifier`` of the notifications, such as an app's identifier for each
/// conversation, and people their ``NotificationContent/person``, by the app's identifier for them. A notification is
/// muted while its thread is, or who it's about is: a mute on someone covers every notification that names them,
/// whatever its thread. The list's ``MutePolicy`` decides what a mute does to each notification it covers: by default
/// it holds the notification back, lets a time-sensitive one through, and never silences a critical one. A
/// ``Notifier`` given the list follows the policy for what it schedules and for what arrives while the app is in the
/// foreground, and a ``PushContentRewriter`` given it for pushes.
///
/// ```swift
/// let files = DiskFileStore(directory: appGroupURL, protection: .completeUntilFirstUserAuthentication)
/// let mutes = MuteList(store: files)
/// try mutes.mute("chat-7", for: .eightHours)
/// try mutes.mute(sam, for: .oneWeek)   // every notification about Sam, in any thread
/// mutes.isMuted("chat-7")              // true for eight hours
/// ```
///
/// Keep the list in the app group's container, protected until the device's first unlock, as the example does: the app
/// and its notification service extension can both read it whenever a notification arrives, locked or not, and its
/// files can't be read from a device that hasn't been unlocked since it started. Until that first unlock, the mutes
/// can't be read either, so notifications arrive as if nothing were muted. Give the extension's list the same store
/// and the same policy as the app's, to share the list.
///
/// Each mute is a file of its own in the list's directory, so saving one can't overwrite another, whichever process
/// saves it, and ``removeAll()`` removes the directory with every mute in it. A file's name is a hash of what it mutes,
/// not its identifier; a hash isn't encryption, which is one more reason to keep the files where only the app can read
/// them.
public final class MuteList: Sendable {
    /// Decides what a mute does to a notification it covers.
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
    ///   - policy: What a mute does to a notification it covers; ``MutePolicy/standard`` by default.
    ///   - now: The clock that says when a mute starts, and whether it has ended.
    ///   - log: Where the list notes what it does, under the "notifications.mutes" category: threads and people muted
    ///     and unmuted, mutes that ended, the effect of a mute on a notification, and mutes it couldn't read or save.
    ///     Thread and person identifiers are redacted.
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

    // MARK: Threads

    /// Mutes `thread` for `length`, replacing any mute it had: until it's unmuted by default. A length of no time, or
    /// less, unmutes it.
    ///
    /// - Throws: What the store throws when it can't save the mute, such as when the disk is full.
    public func mute(_ thread: String, for length: MuteLength = .always) throws {
        try setMute(on: .thread(thread), for: length)
    }

    /// Unmutes `thread`. Does nothing when it isn't muted.
    ///
    /// - Throws: What the store throws when it can't remove the mute.
    public func unmute(_ thread: String) throws {
        try removeMute(on: .thread(thread))
    }

    /// Whether `thread` is muted now. A thread whose mute can't be read now, such as before the device's first
    /// unlock with a store protected until then, counts as not muted.
    public func isMuted(_ thread: String) -> Bool {
        muteEnd(on: .thread(thread)) != nil
    }

    /// When the mute on `thread` ends: `Date.distantFuture` when it lasts until it's unmuted, and nil when the thread
    /// isn't muted, or its mute can't be read now.
    public func muteEnd(for thread: String) -> Date? {
        muteEnd(on: .thread(thread))
    }

    // MARK: People

    /// Mutes `person` for `length`, replacing any mute on them: until they're unmuted by default. A length of no time,
    /// or less, unmutes them. The mute covers every notification about them, whatever its thread.
    ///
    /// - Throws: What the store throws when it can't save the mute, such as when the disk is full.
    public func mute(_ person: PersonID, for length: MuteLength = .always) throws {
        try setMute(on: .person(person), for: length)
    }

    /// Unmutes `person`. Does nothing when they aren't muted.
    ///
    /// - Throws: What the store throws when it can't remove the mute.
    public func unmute(_ person: PersonID) throws {
        try removeMute(on: .person(person))
    }

    /// Whether `person` is muted now. Someone whose mute can't be read now, such as before the device's first unlock
    /// with a store protected until then, counts as not muted.
    public func isMuted(_ person: PersonID) -> Bool {
        muteEnd(on: .person(person)) != nil
    }

    /// When the mute on `person` ends: `Date.distantFuture` when it lasts until they're unmuted, and nil when they
    /// aren't muted, or their mute can't be read now.
    public func muteEnd(for person: PersonID) -> Date? {
        muteEnd(on: .person(person))
    }

    // MARK: Notifications

    /// What the mutes do now to a notification with `content`: ``MutePolicy/Effect/deliver`` when neither its thread
    /// nor who it's about is muted, and otherwise what the ``policy`` decides.
    ///
    /// Use it for what the app shows or plays itself, such as an in-app banner, so the app treats a mute as its
    /// notifications do.
    public func effect(on content: NotificationContent) -> MutePolicy.Effect {
        activeMute(on: content)?.effect ?? .deliver
    }

    /// Unmutes every thread and every person, and removes what the list saved.
    ///
    /// - Throws: What the store throws when it can't remove the list's directory; some may stay muted.
    public func removeAll() throws {
        do {
            try store.remove(directory)
        } catch {
            log.error("Couldn't unmute every thread and person: \(error)")
            throw error
        }
        log.info("Unmuted every thread and person")
    }

    /// Adds the list's step to a data wipe: it unmutes every thread and person and removes what the list saved. When
    /// it can't, it throws, so the wipe stays pending and runs it again.
    public func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("notification-mutes") { [self] in
            try removeAll()
        })
    }

    // MARK: Reading

    /// The mutes on `content` now, if there are any: what they do to the content, and when the last of them ends,
    /// as the content stays muted until then.
    func activeMute(on content: NotificationContent) -> (effect: MutePolicy.Effect, end: Date)? {
        let thread = content.threadIdentifier.flatMap { thread in muteEnd(on: .thread(thread)).map { (thread, $0) } }
        let person = content.person.flatMap { person in muteEnd(on: .person(person)).map { (person, $0) } }
        guard let end = [thread?.1, person?.1].compactMap(\.self).max() else { return nil }
        let effect = policy.effect(on: content)
        let decision = String(describing: effect)
        switch (thread?.0, person?.0) {
        case let (thread?, person?):
            log.debug("""
                The mutes on thread \(redacted: thread) and person \(redacted: person) decide: \(public: decision)
                """)
        case let (thread?, nil):
            log.debug("The mute on thread \(redacted: thread) decides: \(public: decision)")
        case let (nil, person?):
            log.debug("The mute on person \(redacted: person) decides: \(public: decision)")
        case (nil, nil):
            break
        }
        return (effect, end)
    }

    // MARK: Mutes by key

    /// What a mute is on: a thread, or a person.
    enum Key {
        case thread(String)
        case person(PersonID)

        /// The identifier's text.
        var text: String {
            switch self {
            case .thread(let thread): thread
            case .person(let person): person.rawValue
            }
        }

        /// What it is, for logs.
        var kind: String {
            switch self {
            case .thread: "thread"
            case .person: "person"
            }
        }

        /// The byte its file's name is hashed from first, so a thread's file never names a person's.
        var tag: UInt8 {
            switch self {
            case .thread: 1
            case .person: 2
            }
        }
    }

    private func setMute(on key: Key, for length: MuteLength) throws {
        let date = now()
        let end = length.end(startingAt: date)
        guard end > date else {
            log.debug("Unmuting \(public: key.kind) \(redacted: key.text) in place of muting it for no time")
            try removeMute(on: key)
            return
        }
        do {
            try store.save(Self.encode(end), to: path(for: key))
        } catch {
            log.error("Couldn't mute \(public: key.kind) \(redacted: key.text): \(error)")
            throw error
        }
        if end == .distantFuture {
            log.info("Muted \(public: key.kind) \(redacted: key.text) until unmuted")
        } else {
            let duration = Duration.seconds(end.timeIntervalSince(date))
            log.info("Muted \(public: key.kind) \(redacted: key.text) for \(duration)")
        }
    }

    private func removeMute(on key: Key) throws {
        do {
            try store.remove(path(for: key))
        } catch {
            log.error("Couldn't unmute \(public: key.kind) \(redacted: key.text): \(error)")
            throw error
        }
        log.info("Unmuted \(public: key.kind) \(redacted: key.text)")
    }

    private func muteEnd(on key: Key) -> Date? {
        let path = path(for: key)
        guard let end = loadEnd(path) else { return nil }
        guard end <= now() else { return end }
        // Ended: tidy its own file away, unless it was muted again meanwhile.
        if let current = loadEnd(path), current <= now() {
            do {
                try store.remove(path)
                log.debug("Tidied away the ended mute on \(public: key.kind) \(redacted: key.text)")
            } catch {
                log.warning("Couldn't tidy away the ended mute on \(public: key.kind) \(redacted: key.text): \(error)")
            }
        }
        return nil
    }

    private func loadEnd(_ path: String) -> Date? {
        let data: Data?
        do {
            data = try store.load(path)
        } catch {
            log.warning("Couldn't read a mute, so it counts as not muted: \(error)")
            return nil
        }
        guard let data else { return nil }
        guard let end = Self.decode(data) else {
            log.warning("Couldn't decode a mute, so it counts as not muted")
            return nil
        }
        return end
    }

    // MARK: Saving

    /// The file a mute is saved in: named by the hex of the first 16 bytes of the SHA-256 hash of the key's tag and
    /// its identifier in canonical composed form, so equal identifiers name the same file, as Swift compares them, and
    /// a thread's never names a person's.
    func path(for key: Key) -> String {
        var hashed = Data([key.tag])
        hashed.append(contentsOf: key.text.precomposedStringWithCanonicalMapping.utf8)
        let hash = SHA256.hash(data: hashed)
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
