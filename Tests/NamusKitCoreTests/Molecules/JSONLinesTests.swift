import Foundation
import Testing
@testable import NamusKitCore

struct JSONLinesTests {
    func text(_ entries: [LogEntry]) -> String {
        String(bytes: entries.jsonLines(), encoding: .utf8) ?? "<not UTF-8>"
    }

    func entry(_ message: String, level: LogLevel = .info, category: String = "sync") -> LogEntry {
        LogEntry(level: level, category: category, message: message, date: fixedDate)
    }

    @Test func anEntryIsOneLineWithItsKeysInAFixedOrder() {
        let expected = #"{"date":"2026-12-08T09:30:00.250Z","level":"info","category":"sync","#
            + #""message":"Synced 3 items"}"#
        #expect(text([entry("Synced 3 items")]) == expected + "\n")
    }

    @Test func noEntriesGiveEmptyData() {
        #expect([LogEntry]().jsonLines().isEmpty)
    }

    @Test func entriesKeepTheirOrderOnePerLine() {
        let lines = text([entry("one"), entry("two"), entry("three")]).split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines.map { $0.contains(#""message":"one""#) } == [true, false, false])
        #expect(lines[2].contains(#""message":"three""#))
    }

    @Test func levelsAreWrittenByName() {
        let lines = text(LogLevel.allCases.map { entry("x", level: $0) }).split(separator: "\n")
        let names = ["debug", "info", "notice", "warning", "error"]
        #expect(zip(lines, names).allSatisfy { line, name in line.contains(#""level":"\#(name)""#) })
    }

    @Test func datesAreUTCWithMilliseconds() {
        let date = Date(timeIntervalSince1970: 1_796_722_200.1234)
        let line = text([LogEntry(level: .info, category: "c", message: "m", date: date)])
        #expect(line.hasPrefix(#"{"date":"2026-12-08T09:30:00.123Z""#))
    }

    @Test(arguments: [
        ("quote \"x\"", #"quote \"x\""#),
        ("back\\slash", #"back\\slash"#),
        ("line\nbreak", #"line\nbreak"#),
        ("carriage\rreturn", #"carriage\rreturn"#),
        ("tab\there", #"tab\there"#),
        ("\u{08}\u{0C}", #"\b\f"#),
        ("bell\u{07}", #"bell\u0007"#),
        ("nul\u{00}", #"nul\u0000"#),
        ("escape\u{1B}", #"escape\u001b"#),
        ("unit\u{1F}", #"unit\u001f"#),
        ("unicode ✓ é 🙂", "unicode ✓ é 🙂"),
        ("slash / stays", "slash / stays")
    ])
    func messagesAreEscapedAsJSONStrings(message: String, escaped: String) {
        #expect(text([entry(message)]).contains(#""message":"\#(escaped)"}"#))
    }

    @Test func everyLineParsesAsJSONWithTheEntrysFields() throws {
        let entries = [
            entry("first \"quoted\"\nline", level: .warning, category: "storage"),
            entry("second ✓", level: .debug, category: "sync")
        ]
        let lines = text(entries).split(separator: "\n")
        try #require(lines.count == 2)
        for (line, entry) in zip(lines, entries) {
            let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
            let fields = try #require(object as? [String: String])
            #expect(fields == [
                "date": "2026-12-08T09:30:00.250Z",
                "level": "\(entry.level)",
                "category": entry.category,
                "message": entry.message
            ])
        }
    }

    @Test func anInMemorySinksEntriesExportInTheOrderTheyWereWritten() {
        let sink = InMemoryLogSink(capacity: 2)
        let log = Log(category: "sync", sink: sink, now: { fixedDate })
        log.info("one")
        log.info("two")
        log.info("three")
        #expect(text(sink.entries) == text([entry("two"), entry("three")]))
    }
}
