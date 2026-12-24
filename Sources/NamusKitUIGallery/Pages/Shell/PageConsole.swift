import Foundation
import NamusKitCore
import NamusKitUI
import Observation
import Synchronization

/// One entry the console shows, numbered in the order it was written, so a list keeps each row as older entries make
/// way for newer ones.
struct PageConsoleLine: Identifiable, Equatable, Sendable {
    /// The entry's place among every entry the sink was given, from zero.
    let id: Int
    /// The entry, as the log wrote it: already redacted.
    let entry: LogEntry
}

/// The log sink behind the shell's console: Core's in-memory sink keeps the most recent entries, and each one given is
/// numbered and signalled to the one console following it.
final class PageConsoleSink: LogSink {
    /// How many entries the sink has been given, and the console following it.
    private struct Tally {
        var recorded = 0
        var changes: AsyncStream<Void>.Continuation?
    }

    private let store: InMemoryLogSink
    private let tally = Mutex(Tally())

    /// A sink that keeps the `capacity` most recent entries.
    init(capacity: Int) {
        store = InMemoryLogSink(capacity: capacity)
    }

    /// Keeps `entry`, pushing out the oldest once full, and signals the console following.
    func record(_ entry: LogEntry) {
        tally.withLock { tally in
            store.record(entry)
            tally.recorded += 1
            tally.changes?.yield()
        }
    }

    /// The entries kept, oldest first, each numbered in the order it was given.
    var lines: [PageConsoleLine] {
        tally.withLock { tally in
            let entries = store.entries
            let first = tally.recorded - entries.count
            return entries.enumerated().map { PageConsoleLine(id: first + $0.offset, entry: $0.element) }
        }
    }

    /// Forgets every entry kept. The numbering goes on, so no number is used twice.
    func removeAll() {
        tally.withLock { tally in
            store.removeAll()
            tally.changes?.yield()
        }
    }

    /// A stream that yields after each change, holding at most one signal while the console is busy, so a burst of
    /// entries costs one read. A new stream ends the one before: one console follows the sink at a time.
    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        tally.withLock { tally in
            tally.changes?.finish()
            tally.changes = continuation
        }
        return stream
    }
}

/// The shell's log console: the entries written below the shell, oldest first, from the level chosen up.
///
/// Its ``log`` writes every level, as a debug build's gallery does; give it to the page with `.log(_:)` and the console
/// holds what the page, its template and its components write. It reads the sink only while it's followed, with no
/// timer.
@MainActor
@Observable
final class PageConsole {
    /// The sink the console reads.
    let sink: PageConsoleSink
    /// The log to give the page: every level, into the console.
    let log: Log

    /// The entries read, oldest first.
    private(set) var lines: [PageConsoleLine] = []
    /// The lowest level shown.
    var minimumLevel = LogLevel.debug

    /// The entries at ``minimumLevel`` or above, oldest first.
    var shown: [PageConsoleLine] {
        lines.filter { $0.entry.level >= minimumLevel }
    }

    /// A console that keeps the `capacity` most recent entries, its log hashing identifiers with `redactor` and
    /// dating entries by `now`.
    init(capacity: Int = 500, redactor: Redactor = Redactor(), now: @escaping @Sendable () -> Date = { Date() }) {
        let sink = PageConsoleSink(capacity: capacity)
        self.sink = sink
        log = Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: now)
    }

    /// Reads the entries the sink holds now.
    func refresh() {
        lines = sink.lines
    }

    /// Forgets every entry, in the sink too.
    func clear() {
        sink.removeAll()
        lines = []
    }

    /// Reads the entries, then reads them again after each change, until the task is cancelled or another console
    /// follows the sink.
    func follow() async {
        let changes = sink.changes()
        refresh()
        for await _ in changes {
            refresh()
        }
    }
}
