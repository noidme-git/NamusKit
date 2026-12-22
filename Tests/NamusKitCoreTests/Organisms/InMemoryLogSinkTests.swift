import Foundation
import os
import Synchronization
import Testing
@testable import NamusKitCore

struct InMemoryLogSinkTests {
    func entry(_ message: String, level: LogLevel = .info) -> LogEntry {
        LogEntry(level: level, category: "test", message: message, date: fixedDate)
    }

    @Test func keepsEntriesOldestFirst() {
        let sink = InMemoryLogSink()
        sink.record(entry("first"))
        sink.record(entry("second"))
        #expect(sink.entries == [entry("first"), entry("second")])
    }

    @Test func whenFullEachNewEntryPushesOutTheOldest() {
        let sink = InMemoryLogSink(capacity: 3)
        for index in 0..<5 {
            sink.record(entry("\(index)"))
        }
        #expect(sink.entries.map(\.message) == ["2", "3", "4"])
    }

    @Test(arguments: [1, 2, 3, 7, 10, 11, 25])
    func keepsTheLatestInOrderHoweverManyTimesItWrapsAround(count: Int) {
        let sink = InMemoryLogSink(capacity: 4)
        for index in 0..<count {
            sink.record(entry("\(index)"))
        }
        let expected = (max(0, count - 4)..<count).map { "\($0)" }
        #expect(sink.entries.map(\.message) == expected)
    }

    @Test func aCapacityOfOneKeepsTheLatestEntry() {
        let sink = InMemoryLogSink(capacity: 1)
        sink.record(entry("first"))
        sink.record(entry("second"))
        #expect(sink.entries == [entry("second")])
    }

    @Test func removeAllForgetsEveryEntryAndStartsAfresh() {
        let sink = InMemoryLogSink(capacity: 2)
        for index in 0..<5 {
            sink.record(entry("\(index)"))
        }
        sink.removeAll()
        #expect(sink.entries.isEmpty)
        sink.record(entry("after"))
        #expect(sink.entries == [entry("after")])
    }

    @Test func theDefaultCapacityIsTenThousand() {
        #expect(InMemoryLogSink().capacity == 10_000)
    }

    @Test func entriesRecordedFromManyTasksAreAllKept() async {
        let sink = InMemoryLogSink()
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<1_000 {
                group.addTask { sink.record(entry("\(index)")) }
            }
        }
        #expect(Set(sink.entries.map(\.message)) == Set((0..<1_000).map { "\($0)" }))
    }

    @Test(.timeLimit(.minutes(1)))
    func aWaitForAnEntryEndsWhenWorkElsewhereWritesIt() async {
        let sink = InMemoryLogSink()
        let queue = DispatchQueue(label: "elsewhere")
        sink.record(entry("before"))

        async let waited = sink.waitForEntry { $0.message == "done" }
        queue.async {
            sink.record(entry("working"))
            sink.record(entry("done"))
        }

        #expect(await waited == entry("done"))
    }

    @Test func aWaitForAnEntryKeptAlreadyEndsAtOnceWithTheOldest() async {
        let sink = InMemoryLogSink()
        sink.record(entry("done", level: .debug))
        sink.record(entry("done", level: .error))

        #expect(await sink.waitForEntry { $0.message == "done" } == entry("done", level: .debug))
    }

    @Test(.timeLimit(.minutes(1)))
    func aCancelledWaitEndsWithNothing() async {
        let sink = InMemoryLogSink()
        let waiting = Task { await sink.waitForEntry { $0.message == "never" } }

        waiting.cancel()

        #expect(await waiting.value == nil)
        sink.record(entry("never"))
        #expect(sink.entries == [entry("never")])
    }
}

struct FanOutLogSinkTests {
    @Test func everySinkReceivesEveryEntryInOrder() {
        let first = InMemoryLogSink()
        let second = InMemoryLogSink()
        let sink = FanOutLogSink([first, second])
        let entries = [
            LogEntry(level: .info, category: "a", message: "one", date: fixedDate),
            LogEntry(level: .error, category: "b", message: "two", date: fixedDate)
        ]
        for entry in entries {
            sink.record(entry)
        }
        #expect(first.entries == entries)
        #expect(second.entries == entries)
    }

    @Test func aLogCanWriteToSeveralSinksAtOnce() {
        let first = InMemoryLogSink()
        let second = InMemoryLogSink()
        let log = Log(category: "app", sink: FanOutLogSink([first, second]), now: { fixedDate })
        log.info("started")
        #expect(first.entries.map(\.message) == ["started"])
        #expect(second.entries == first.entries)
    }
}

struct SystemLogSinkTests {
    let systemLog = RecordingSystemLog()

    func makeSink(privacy: SystemLogSink.Privacy) -> SystemLogSink {
        let systemLog = systemLog
        return SystemLogSink(subsystem: "com.example.tests", privacy: privacy) { subsystem, category in
            systemLog.writer(subsystem: subsystem, category: category)
        }
    }

    func entry(_ message: String, level: LogLevel, category: String) -> LogEntry {
        LogEntry(level: level, category: category, message: message, date: fixedDate)
    }

    @Test func levelsAreWrittenAtTheMatchingSystemLogTypes() {
        #expect(SystemLogSink.type(for: .debug) == .debug)
        #expect(SystemLogSink.type(for: .info) == .info)
        #expect(SystemLogSink.type(for: .notice) == .default)
        #expect(SystemLogSink.type(for: .warning) == .error)
        #expect(SystemLogSink.type(for: .error) == .error)
    }

    @Test func messagesArePrivateUnlessTheSinkIsMadePublic() {
        #expect(SystemLogSink(subsystem: "com.example.tests").privacy == .private)
        #expect(SystemLogSink(subsystem: "com.example.tests", privacy: .public).privacy == .public)
    }

    @Test(arguments: [SystemLogSink.Privacy.private, .public])
    func eachEntryIsWrittenUnderItsCategoryAtItsTypeWithTheSinksPrivacy(privacy: SystemLogSink.Privacy) {
        let sink = makeSink(privacy: privacy)
        sink.record(entry("synced", level: .info, category: "sync"))
        sink.record(entry("retrying", level: .warning, category: "uploads"))
        let isPrivate = privacy == .private
        #expect(systemLog.lines == [
            RecordingSystemLog.Line(
                subsystem: "com.example.tests", category: "sync", type: .info, message: "synced", isPrivate: isPrivate
            ),
            RecordingSystemLog.Line(
                subsystem: "com.example.tests", category: "uploads", type: .error, message: "retrying",
                isPrivate: isPrivate
            )
        ])
    }

    @Test func aSinkMadeWithoutAPrivacyHidesItsMessages() {
        let systemLog = systemLog
        let sink = SystemLogSink(subsystem: "com.example.tests") { subsystem, category in
            systemLog.writer(subsystem: subsystem, category: category)
        }
        sink.record(entry("synced", level: .info, category: "sync"))
        #expect(systemLog.lines.map(\.isPrivate) == [true])
    }

    @Test func eachCategoryGetsOneWriterFromManyTasks() async {
        let sink = makeSink(privacy: .private)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<30 {
                group.addTask {
                    sink.record(entry("entry \(index)", level: .debug, category: "category\(index % 3)"))
                }
            }
        }
        #expect(systemLog.lines.count == 30)
        #expect(systemLog.writersMade.sorted() == ["category0", "category1", "category2"])
    }

    @Test func theSystemsOwnLogTakesEntries() {
        // Writes to the real system log, which a test can't read back: this checks only that recording works.
        let sink = SystemLogSink(subsystem: "com.example.tests")
        sink.record(entry("entry", level: .debug, category: "tests"))
        #expect(sink.subsystem == "com.example.tests")
    }
}

/// Stands in for the system log: records what each category's writer was asked to write, and how.
final class RecordingSystemLog: Sendable {
    /// One message as the system log would have received it.
    struct Line: Equatable, Sendable {
        var subsystem: String
        var category: String
        var type: OSLogType
        var message: String
        var isPrivate: Bool
    }

    private let recorded = Mutex<[Line]>([])
    private let categories = Mutex<[String]>([])

    /// Every message written, oldest first.
    var lines: [Line] {
        recorded.withLock { $0 }
    }

    /// The categories writers were made for, in the order they were made.
    var writersMade: [String] {
        categories.withLock { $0 }
    }

    func writer(subsystem: String, category: String) -> any SystemLogWriter {
        categories.withLock { $0.append(category) }
        return Writer(log: self, subsystem: subsystem, category: category)
    }

    private func append(_ line: Line) {
        recorded.withLock { $0.append(line) }
    }

    private struct Writer: SystemLogWriter {
        let log: RecordingSystemLog
        let subsystem: String
        let category: String

        func writePrivate(_ message: String, type: OSLogType) {
            log.append(Line(subsystem: subsystem, category: category, type: type, message: message, isPrivate: true))
        }

        func writePublic(_ message: String, type: OSLogType) {
            log.append(Line(subsystem: subsystem, category: category, type: type, message: message, isPrivate: false))
        }
    }
}
