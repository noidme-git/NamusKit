import Foundation
import NamusKitCore

/// One value kept as JSON in one file of a store, so a service picks up where it was at the next launch.
///
/// It writes each step to its owner's log: what it kept and forgot, and what it couldn't read, write or remove. A
/// file it can never read, such as one an older version wrote, is forgotten. One it can't read now, such as before the
/// device's first unlock when the file is protected, stays as it is: until a later ``load()`` reads it, the saved
/// value is unavailable, and ``keep(_:)`` neither overwrites nor removes it.
struct SavedValue<Value: Codable>: Sendable {
    /// What a ``SavedValue/load()`` found.
    enum Loaded {
        /// Nothing is kept, or what was kept could never be read and is forgotten.
        case nothing
        /// The value kept from before.
        case value(Value)
        /// A file is kept, but it can't be read now: it stays as it is for a later load.
        case unavailable
    }

    /// Where the value is kept.
    private let store: any FileStore
    /// The file it's kept in.
    private let path: String
    /// What the value is, for logs, such as "SOS".
    private let name: String
    private let log: Log
    /// Whether a value is kept now, as far as this launch knows.
    private(set) var isKept = false
    /// Whether what's kept has been read, or found to be nothing: false until the first load, and after a load that
    /// couldn't read the file. While it's false, ``keep(_:)`` leaves the file alone.
    private(set) var isAvailable = false

    /// Creates a saved value, which reads nothing until ``load()``.
    ///
    /// - Parameters:
    ///   - store: Where the value is kept.
    ///   - path: The file it's kept in.
    ///   - name: What the value is, for logs.
    ///   - log: Where each step is written, under the owner's category.
    init(store: any FileStore, path: String, name: String, log: Log) {
        self.store = store
        self.path = path
        self.name = name
        self.log = log
    }

    /// Reads the value kept from before: nothing, the value, or unavailable when the file can't be read now.
    mutating func load() -> Loaded {
        do {
            guard let data = try store.load(path) else {
                isAvailable = true
                return .nothing
            }
            let value = try JSONDecoder().decode(Value.self, from: data)
            isAvailable = true
            isKept = true
            return .value(value)
        } catch let error as DecodingError {
            log.error("Couldn't read what was kept for the \(public: name), so it's forgotten: \(error)")
            isAvailable = true
            removeKept()
            return .nothing
        } catch {
            log.error("Couldn't read what was kept for the \(public: name) now; it stays as it is: \(error)")
            isAvailable = false
            return .unavailable
        }
    }

    /// Keeps `value` for the next launch, or forgets what's kept when it's nil. While what's kept can't be read, it
    /// leaves the file as it is.
    mutating func keep(_ value: Value?) {
        guard isAvailable else {
            log.debug("Left the kept \(public: name) as it is: it can't be read yet")
            return
        }
        guard let value else {
            if isKept {
                removeKept()
                log.debug("Forgot the kept \(public: name): nothing is left to do")
            }
            return
        }
        do {
            try store.save(JSONEncoder().encode(value), to: path)
            if !isKept {
                isKept = true
                log.debug("Kept the \(public: name) for the next launch")
            }
        } catch {
            log.error("Couldn't keep the \(public: name) for the next launch: \(error)")
        }
    }

    /// Forgets what's kept, as a data wipe does, whether or not it could be read; what's kept from then on replaces
    /// nothing.
    ///
    /// - Throws: What the store throws when it can't remove the file.
    mutating func forget() throws {
        try store.remove(path)
        isKept = false
        isAvailable = true
    }

    private mutating func removeKept() {
        do {
            try forget()
        } catch {
            log.error("Couldn't forget what was kept for the \(public: name): \(error)")
        }
    }
}
