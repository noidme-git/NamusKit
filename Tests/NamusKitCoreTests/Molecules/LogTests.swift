import Foundation
import Testing
@testable import NamusKitCore

/// Code that logs, written the way the kits are: it takes a log, silent by default, and writes under its own category.
struct Uploader {
    private let log: Log

    init(log: Log = .disabled) {
        var log = log
        log.category = "uploads"
        self.log = log
    }

    func upload(_ count: Int) {
        log.info("Uploaded \(count) files")
    }
}

struct LogTests {
    let sink = InMemoryLogSink()

    func makeLog(minimumLevel: LogLevel = .debug, redactor: Redactor? = nil) -> Log {
        Log(category: "sync", sink: sink, minimumLevel: minimumLevel, redactor: redactor, now: { fixedDate })
    }

    @Test func anEntryCarriesTheLevelCategoryMessageAndTheClocksDate() {
        makeLog().notice("Synced \(3) items")
        let expected = LogEntry(level: .notice, category: "sync", message: "Synced 3 items", date: fixedDate)
        #expect(sink.entries == [expected])
    }

    @Test(arguments: LogLevel.allCases)
    func eachLevelsMethodWritesThatLevel(level: LogLevel) {
        let log = makeLog()
        switch level {
        case .debug: log.debug("message")
        case .info: log.info("message")
        case .notice: log.notice("message")
        case .warning: log.warning("message")
        case .error: log.error("message")
        }
        #expect(sink.entries.map(\.level) == [level])
    }

    @Test func aLevelDecidedAtRunTimeIsWritten() {
        makeLog().write("retrying", at: .warning)
        #expect(sink.entries.map(\.level) == [.warning])
        #expect(sink.entries.map(\.message) == ["retrying"])
    }

    @Test func entriesBelowTheMinimumLevelAreDropped() {
        let log = makeLog(minimumLevel: .warning)
        log.debug("debug")
        log.info("info")
        log.notice("notice")
        log.warning("warning")
        log.error("error")
        #expect(sink.entries.map(\.message) == ["warning", "error"])
    }

    @Test func aMessageBelowTheMinimumLevelIsNeverBuilt() {
        let built = Counter()
        func message() -> LogMessage {
            built.increment()
            return "expensive"
        }
        let log = makeLog(minimumLevel: .info)
        log.debug(message())
        #expect(built.value == 0)
        log.info(message())
        #expect(built.value == 1)
    }

    @Test func theMinimumLevelIsInfoUnlessSaidOtherwise() {
        #expect(Log(category: "sync", sink: sink).minimumLevel == .info)
    }

    @Test func aCopyCanWriteUnderAnotherCategory() {
        let log = makeLog()
        var storage = log
        storage.category = "storage"
        storage.info("saved")
        log.info("synced")
        #expect(sink.entries.map(\.category) == ["storage", "sync"])
    }

    @Test func aCopyCanChangeItsMinimumLevelAlone() {
        let log = makeLog(minimumLevel: .info)
        var verbose = log
        verbose.minimumLevel = .debug
        verbose.debug("from the copy")
        log.debug("from the original")
        #expect(sink.entries.map(\.message) == ["from the copy"])
    }

    @Test func aLevelBelowTheMinimumIsDroppedWhenDecidedAtRunTime() {
        makeLog(minimumLevel: .warning).write("detail", at: .info)
        #expect(sink.entries.isEmpty)
    }

    @Test func identifiersAreWrittenAsTheRedactorsTokens() {
        makeLog(redactor: Redactor(salt: testSalt)).info("Synced for \(redacted: "peer-42")")
        #expect(sink.entries.map(\.message) == ["Synced for <id:48ee1f>"])
    }

    @Test func identifiersAreHiddenWithoutARedactor() {
        makeLog().info("Synced for \(redacted: "peer-42")")
        #expect(sink.entries.map(\.message) == ["Synced for <redacted>"])
    }

    // MARK: Taking a log

    @Test func theDisabledLogNeverBuildsItsMessages() {
        let built = Counter()
        func message() -> LogMessage {
            built.increment()
            return "expensive"
        }
        Log.disabled.error(message())
        Log.disabled.write(message(), at: .error)
        #expect(built.value == 0)
    }

    @Test func aCopyOfTheDisabledLogStaysSilentWhateverItsLevel() {
        let built = Counter()
        var log = Log.disabled
        log.category = "sync"
        log.minimumLevel = .debug
        log.debug("\(built.incremented())")
        #expect(built.value == 0)
    }

    @Test func codeGivenALogWritesUnderItsOwnCategoryThroughTheAppsSink() {
        Uploader(log: makeLog()).upload(3)
        let expected = LogEntry(level: .info, category: "uploads", message: "Uploaded 3 files", date: fixedDate)
        #expect(sink.entries == [expected])
    }

    @Test func eachEntryIsDatedWhenItIsWritten() {
        let tick = Counter()
        let log = Log(category: "sync", sink: sink, minimumLevel: .debug) {
            tick.increment()
            return Date(timeIntervalSince1970: Double(tick.value))
        }
        log.info("first")
        log.info("second")
        #expect(sink.entries.map(\.date) == [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2)])
    }
}
