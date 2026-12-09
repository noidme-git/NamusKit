import Foundation
import Testing

/// Every kit reads and waits on the clock it's given through Core's `Stopwatch`, the one type that erases a clock's
/// `Instant`, checked on every test run: a kit that keeps its own `sleep` or `elapsed` closure instead, under any name,
/// fails here rather than becoming another private copy.
///
/// Kits name the clock they're given `clock`, so the check looks for `clock.now` and `clock.sleep` outside comments.
/// It reads the whole package, every kit, so it sits with the highest level.
struct ClockUseTests {
    /// The one file that reads and waits on a clock, relative to `Sources`.
    static let owner = "NamusKitCore/Atoms/Stopwatch.swift"

    // MARK: The package

    @Test("Only the stopwatch reads or waits on a kit's clock")
    func onlyTheStopwatchUsesTheClock() throws {
        let sources = PackageLayoutTests.root.appending(path: "Sources")
        var uses: [String] = []
        for path in try PackageLayout.files(in: sources).sorted() where path.hasSuffix(".swift") && path != Self.owner {
            let source = try String(contentsOf: sources.appending(path: path), encoding: .utf8)
            uses += ClockUse.lines(in: source).map { "\(path):\($0)" }
        }
        #expect(uses == [])
    }

    @Test("The stopwatch is where the clock is read and waited on")
    func theOwnerUsesTheClock() throws {
        let source = try String(
            contentsOf: PackageLayoutTests.root.appending(path: "Sources").appending(path: Self.owner),
            encoding: .utf8
        )
        #expect(ClockUse.lines(in: source).isEmpty == false)
    }

    // MARK: The check

    @Test("Reading the clock and waiting on it are found, by line")
    func readsAndWaits() {
        let source = """
            let start = clock.now
            sleep = { try await clock.sleep(for: $0) }
            try await clock.sleep(until: deadline, tolerance: nil)
            """
        #expect(ClockUse.lines(in: source) == [1, 2, 3])
    }

    @Test("Comments, the stopwatch's own calls and other names aren't uses of the clock")
    func notUses() {
        let source = """
            /// Pass a clock: `clock.sleep(for:)` is called for you.
            // let start = clock.now
            try await stopwatch.sleep(for: .seconds(1))
            let deadline = stopwatch.elapsed + timeout
            let start = deviceClock.now
            try await Task.sleep(for: .zero)
            """
        #expect(ClockUse.lines(in: source) == [])
    }
}

/// Finds code that reads or waits on a clock by hand, as `Stopwatch` does.
enum ClockUse {
    /// The numbers of the lines in `source`, from 1, that read or wait on a value named `clock`, leaving out comments.
    static func lines(in source: String) -> [Int] {
        source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line
            return code.contains(#/\bclock\.(now|sleep)\b/#) ? index + 1 : nil
        }
    }
}
