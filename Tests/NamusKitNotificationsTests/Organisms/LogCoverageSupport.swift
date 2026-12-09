import Foundation
import NamusKitCore
import Synchronization
import Testing

// What the log coverage tests share: entries as a test expects them, checks on what was written, and a file store
// that fails on demand.

extension LogCoverageTests {
    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// notification's words, an identifier, a thread, a category or a device token.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        let categories = Set(LogCoverage.categories.values)
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in personal {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// A file store in memory whose loads, saves and removals fail while a test says so.
final class FailingFileStore: FileStore {
    private let files = InMemoryFileStore()
    private let failures = Mutex((loading: false, saving: false, removing: false))

    /// Whether loading fails, as before the device's first unlock.
    var failsLoading: Bool {
        get { failures.withLock { $0.loading } }
        set { failures.withLock { $0.loading = newValue } }
    }

    /// Whether saving fails, as when the disk is full.
    var failsSaving: Bool {
        get { failures.withLock { $0.saving } }
        set { failures.withLock { $0.saving = newValue } }
    }

    /// Whether removing fails, as when the disk is full.
    var failsRemoving: Bool {
        get { failures.withLock { $0.removing } }
        set { failures.withLock { $0.removing = newValue } }
    }

    func load(_ path: String) throws -> Data? {
        if failsLoading { throw CoreError.deviceLocked }
        return try files.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        if failsSaving { throw CoreError.outOfSpace }
        try files.save(data, to: path)
    }

    func remove(_ path: String) throws {
        if failsRemoving { throw CoreError.outOfSpace }
        try files.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try files.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        if failsRemoving { throw CoreError.outOfSpace }
        files.removeAll()
    }
}
