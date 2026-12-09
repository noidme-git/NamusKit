import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The log reaches the kit's views through the environment. Each test renders a small view tree once, off screen, with
/// a probe that keeps the log it was given, then writes through it.
@MainActor
struct LogEnvironmentTests {
    @Test("A view below .log(_:) writes to that log, under its component's category")
    func handsDown() throws {
        let sink = InMemoryLogSink()
        let probe = LogProbe()
        render(LogProbeView(probe: probe).log(Log(category: "app", sink: sink, minimumLevel: .debug)))
        let log = try #require(probe.log)
        log.component(.banner).debug("probe")
        #expect(sink.entries.map(\.category) == ["ui.banner"])
        #expect(sink.entries.map(\.message) == ["probe"])
    }

    @Test("Without .log(_:), a view's log builds no message and writes nothing")
    func disabledByDefault() throws {
        let probe = LogProbe()
        render(LogProbeView(probe: probe))
        let log = try #require(probe.log)
        let builder = MessageBuilder()
        for component in LoggingComponent.allCases {
            for level in LogLevel.allCases {
                log.component(component).write(builder.message(), at: level)
            }
        }
        #expect(builder.count == 0)
    }

    @Test("The nearest .log(_:) wins, and only below it")
    func nearestWins() throws {
        let outerSink = InMemoryLogSink()
        let innerSink = InMemoryLogSink()
        let outside = LogProbe()
        let inside = LogProbe()
        render(
            VStack {
                LogProbeView(probe: outside)
                LogProbeView(probe: inside).log(Log(category: "inner", sink: innerSink))
            }
            .log(Log(category: "outer", sink: outerSink))
        )
        let outsideLog = try #require(outside.log)
        let insideLog = try #require(inside.log)
        outsideLog.info("outside")
        insideLog.info("inside")
        #expect(outerSink.entries.map(\.message) == ["outside"])
        #expect(innerSink.entries.map(\.message) == ["inside"])
    }

    @Test("A new log put in a reference reaches readers of the same reference")
    func referenceFollowsTheNewestLog() {
        let first = InMemoryLogSink()
        let second = InMemoryLogSink()
        let reference = LogReference(Log(category: "app", sink: first))
        EnvironmentLog.log(from: reference).info("before")
        reference.log = Log(category: "app", sink: second)
        EnvironmentLog.log(from: reference).info("after")
        #expect(first.entries.map(\.message) == ["before"])
        #expect(second.entries.map(\.message) == ["after"])
    }

    @Test("The environment hands down no reference until .log(_:) sets one")
    func noReferenceByDefault() {
        #expect(EnvironmentValues().logReference == nil)
    }

    @Test("Each component writes under \"ui.\" and its name, in lower case", arguments: LoggingComponent.allCases)
    func categories(component: LoggingComponent) {
        let sink = InMemoryLogSink()
        Log(category: "app", sink: sink, minimumLevel: .warning).component(component).error("probe")
        #expect(sink.entries.map(\.category) == [component.category])
        #expect(component.category.wholeMatch(of: #/ui\.[a-z]+(-[a-z]+)*/#) != nil)
    }

    private func render(_ view: some View) {
        let renderer = ImageRenderer(content: view)
        _ = renderer.cgImage
    }
}

/// Counts how many log messages were built: a disabled log never builds one.
@MainActor
final class MessageBuilder {
    private(set) var count = 0

    /// A message, counted as it's built.
    func message() -> LogMessage {
        count += 1
        return "probe"
    }
}

/// The log a probe view was given.
@MainActor
private final class LogProbe {
    var log: Log?
}

private struct LogProbeView: View {
    let probe: LogProbe

    @EnvironmentLog private var log

    var body: some View {
        Text(verbatim: record())
    }

    /// Keeps the log the view was given, and returns its text. Only a probe reads its log in `body`.
    private func record() -> String {
        probe.log = log
        return "Probe"
    }
}
