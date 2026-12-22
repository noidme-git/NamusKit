import Foundation
import NamusKitCore
import NamusKitWire

/// One value kept in one file of a store, so a service picks up where it was at the next launch.
///
/// The file is a NamusKitWire envelope: the number of the form it's written in, then the value as JSON. It writes each
/// step to its owner's log: what it kept and forgot, and what it couldn't read, write or remove. A file it can never
/// read, because it's damaged or in a form no longer read, is forgotten. One it can't read now stays as it is: one in a
/// form newer than this version of the kit knows, which a later version reads, or one the store can't read yet, such
/// as before the device's first unlock when the file is protected. Until a later ``load()`` reads it, the saved value
/// is unavailable, and ``keep(_:)`` neither overwrites nor removes it, so what the file holds, such as an escalation a
/// server keeps, isn't lost; only ``forget()`` removes it.
struct SavedValue<Value: Codable>: Sendable {
    /// What a ``SavedValue/load()`` found.
    enum Loaded {
        /// Nothing is kept, or what was kept could never be read and is forgotten.
        case nothing
        /// The value kept from before.
        case value(Value)
        /// A file is kept, but the store can't read it now, such as before the device's first unlock: it stays as it
        /// is for a later load.
        case unavailable
        /// A file is kept in a form newer than this version of the kit reads: it stays as it is for a version that
        /// reads it.
        case newerForm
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

    /// Reads the value kept from before: nothing, the value, unavailable when the store can't read the file now, or
    /// newer form when this version of the kit doesn't read it.
    mutating func load() -> Loaded {
        do {
            guard let data = try store.load(path) else {
                isAvailable = true
                return .nothing
            }
            switch try Self.format.decode(data) {
            case .known(.first, let payload):
                let value = try JSONDecoder().decode(Value.self, from: payload)
                isAvailable = true
                isKept = true
                return .value(value)
            case .unknown(let version, _) where version > UInt64(SavedValueVersion.newest.rawValue):
                log.error("""
                    The \(public: name) kept from before is in form \(version), newer than this version of the kit \
                    reads; it stays as it is
                    """)
                isAvailable = false
                return .newerForm
            case .unknown(let version, _):
                log.error("""
                    Couldn't read what was kept for the \(public: name), so it's forgotten: form \(version) is no \
                    longer read
                    """)
            }
        } catch let error as DecodingError {
            log.error("Couldn't read what was kept for the \(public: name), so it's forgotten: \(error)")
        } catch let error as WireError {
            log.error("Couldn't read what was kept for the \(public: name), so it's forgotten: \(error)")
        } catch {
            log.error("Couldn't read what was kept for the \(public: name) now; it stays as it is: \(error)")
            isAvailable = false
            return .unavailable
        }
        isAvailable = true
        removeKept()
        return .nothing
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
            try store.save(Self.format.encode(JSONEncoder().encode(value), version: .first), to: path)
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

    /// The form the file is written in.
    private static var format: EnvelopeFormat<SavedValueVersion> {
        EnvelopeFormat()
    }

    private mutating func removeKept() {
        do {
            try forget()
        } catch {
            log.error("Couldn't forget what was kept for the \(public: name): \(error)")
        }
    }
}

/// The forms a ``SavedValue`` file is written in. A new one comes only when the newest can't hold what's kept, and a
/// kit keeps a file in a form newer than it knows as it is.
private enum SavedValueVersion: UInt8 {
    /// The value as JSON.
    case first = 1

    /// The newest form this version of the kit reads and writes.
    static let newest = Self.first
}
