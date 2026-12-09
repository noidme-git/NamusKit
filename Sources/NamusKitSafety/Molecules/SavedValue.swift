import Foundation
import NamusKitCore

/// One value kept as JSON in one file of a store, so a service picks up where it was at the next launch.
///
/// It writes each step to its owner's log: what it kept and forgot, and what it couldn't read, write or remove. A
/// file it can never read, such as one an older version wrote, is forgotten; one it can't read now, such as while the
/// device is locked and the file is protected, stays for a later launch.
struct SavedValue<Value: Codable>: Sendable {
    /// Where the value is kept.
    private let store: any FileStore
    /// The file it's kept in.
    private let path: String
    /// What the value is, for logs, such as "SOS".
    private let name: String
    private let log: Log
    /// Whether a value is kept now, as far as this launch knows.
    private(set) var isKept = false

    /// Creates a saved value.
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

    /// The value kept from before, or nil when there's none or it can't be read.
    mutating func loadKept() -> Value? {
        do {
            guard let data = try store.load(path) else { return nil }
            let value = try JSONDecoder().decode(Value.self, from: data)
            isKept = true
            return value
        } catch let error as DecodingError {
            log.error("Couldn't read what was kept for the \(public: name), so it's forgotten: \(error)")
            removeKept()
        } catch {
            log.error("Couldn't read what was kept for the \(public: name) now; it stays for a later launch: \(error)")
        }
        return nil
    }

    /// Keeps `value` for the next launch, or forgets what's kept when it's nil.
    mutating func keep(_ value: Value?) {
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

    /// Forgets what's kept, as a data wipe does.
    ///
    /// - Throws: What the store throws when it can't remove the file.
    mutating func forget() throws {
        try store.remove(path)
        isKept = false
    }

    private mutating func removeKept() {
        do {
            try forget()
        } catch {
            log.error("Couldn't forget what was kept for the \(public: name): \(error)")
        }
    }
}
