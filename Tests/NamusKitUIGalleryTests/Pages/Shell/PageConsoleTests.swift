import Foundation
import NamusKitCore
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The shell's log console: Core's in-memory sink keeps a bounded number of entries, each numbered in the order it was
/// written, and signals the one console following it; the console shows them from the level chosen up.
@MainActor
struct PageConsoleTests {
    @Test("Entries are numbered in the order written, and keep their numbers as older ones make way")
    func numbering() {
        let sink = PageConsoleSink(capacity: 2)
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        log.info("first")
        log.info("second")
        log.info("third")
        #expect(sink.lines.map(\.id) == [1, 2])
        #expect(sink.lines.map(\.entry.message) == ["second", "third"])
        sink.removeAll()
        #expect(sink.lines.isEmpty)
        log.info("fourth")
        #expect(sink.lines.map(\.id) == [3], "cleared entries keep their numbers, so none is reused")
    }

    @Test("Each entry written signals the console following the sink")
    func signals() async {
        let sink = PageConsoleSink(capacity: 10)
        var changes = sink.changes().makeAsyncIterator()
        Log(category: "app", sink: sink).info("written")
        let signal = await changes.next()
        #expect(signal != nil)
    }

    @Test("A console that starts to follow ends the one before, so only one reads the sink")
    func oneFollower() async {
        let sink = PageConsoleSink(capacity: 10)
        var first = sink.changes().makeAsyncIterator()
        _ = sink.changes()
        let signal = await first.next()
        #expect(signal == nil, "the first stream ended")
    }

    @Test("The console writes every level into its sink, and shows those from the level chosen up")
    func levels() {
        let console = PageConsole(redactor: Redactor(salt: Data(repeating: 7, count: 16)))
        console.log.debug("looked")
        console.log.notice("shown")
        console.log.warning("recovered")
        console.refresh()
        #expect(console.lines.map(\.entry.level) == [.debug, .notice, .warning])
        console.minimumLevel = .notice
        #expect(console.shown.map(\.entry.message) == ["shown", "recovered"])
    }

    @Test("Clearing empties the console and its sink")
    func clearing() {
        let console = PageConsole()
        console.log.info("written")
        console.refresh()
        #expect(console.lines.map(\.entry.message) == ["written"])
        console.clear()
        #expect(console.lines.isEmpty)
        console.refresh()
        #expect(console.lines.isEmpty)
    }

    @Test("Following reads what was written before it started")
    func followReadsFirst() async {
        let console = PageConsole()
        console.log.info("written")
        let following = Task { await console.follow() }
        following.cancel()
        await following.value
        #expect(console.lines.map(\.entry.message) == ["written"])
    }
}
