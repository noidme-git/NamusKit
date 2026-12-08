import Foundation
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
    func recordsEntriesInSeveralCategoriesFromManyTasks(privacy: SystemLogSink.Privacy) async {
        let sink = SystemLogSink(subsystem: "com.example.tests", privacy: privacy)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                group.addTask {
                    let category = "category\(index % 3)"
                    sink.record(LogEntry(level: .debug, category: category, message: "entry \(index)", date: .now))
                }
            }
        }
        #expect(sink.subsystem == "com.example.tests")
    }
}
