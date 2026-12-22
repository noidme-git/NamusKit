import Foundation
import Testing

/// Every kit reads and waits on the clock it's given through Core's `Stopwatch`, the one type that erases a clock's
/// `Instant`, checked on every test run: a kit that keeps its own `sleep` or `elapsed` closure instead, under any name,
/// fails here rather than becoming another private copy.
///
/// Kits name the clock they're given `clock`, so the check looks for `clock.now` and `clock.sleep` outside comments. It
/// also looks for time taken from the system's clocks directly, which no test can move: `Task.sleep`, and a
/// `ContinuousClock` or `SuspendingClock` made or read in place. The system's clock comes in only as the default of a
/// `clock: some Clock<Duration>` parameter, except in the few files listed with their reasons. It reads the whole
/// package, every kit, so it sits with the highest level.
struct ClockUseTests {
    /// The one file that reads and waits on a clock, relative to `Sources`.
    static let owner = "NamusKitCore/Atoms/Stopwatch.swift"

    /// The files that take time from the system's clock themselves, relative to `Sources`, each with why it may.
    ///
    /// Each entry is a decision: it goes once its file takes a clock, and the check fails on an entry no longer used.
    static let systemClockUsers: [String: String] = [
        "NamusKitCalls/Organisms/CallKitSystem.swift":
            "CallKit glue: it holds an Accept until shortly before CallKit's own timeout date, and takes no clock yet",
        "NamusKitCalls/Organisms/CallKitSystem+Delegate.swift":
            "CallKit glue: held calls come off hold a moment after the device's other call ends; it takes no clock yet",
        "NamusKitUI/Atoms/Values/ViewClock.swift":
            "the views' clock by default, which a test replaces through the environment",
        "NamusKitUI/Organisms/LoadedImage.swift":
            "the previews' image loader, whose slow load waits an hour so the loading state shows",
        "NamusKitUI/Organisms/EmptyState+Failure.swift":
            "a preview's retry that waits an hour so the button shows its spinner"
    ]

    // MARK: The package

    @Test("Only the stopwatch reads or waits on a kit's clock")
    func onlyTheStopwatchUsesTheClock() throws {
        let uses = try Self.lines(in: Self.sources(), ClockUse.lines(in:)).filter { !$0.hasPrefix(Self.owner + ":") }
        #expect(uses == [])
    }

    @Test("The stopwatch is where the clock is read and waited on")
    func theOwnerUsesTheClock() throws {
        let source = try String(contentsOf: Self.sources().appending(path: Self.owner), encoding: .utf8)
        #expect(ClockUse.lines(in: source).isEmpty == false)
    }

    @Test("Only the files listed take time from the system's clock themselves")
    func onlyTheListedFilesUseTheSystemClock() throws {
        let uses = try Self.lines(in: Self.sources(), ClockUse.systemClockLines(in:)).filter { use in
            !Self.systemClockUsers.keys.contains { use.hasPrefix($0 + ":") }
        }
        #expect(uses == [])
    }

    @Test(
        "Every file listed still takes time from the system's clock",
        arguments: ClockUseTests.systemClockUsers.keys.sorted()
    )
    func everyListedFileStillUsesTheSystemClock(path: String) throws {
        let source = try String(contentsOf: Self.sources().appending(path: path), encoding: .utf8)
        #expect(ClockUse.systemClockLines(in: source).isEmpty == false, "\(path) takes a clock now: remove its entry")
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

    @Test("Waiting on the system's clock, and making or reading one in place, are found, by line")
    func systemClockUses() {
        let source = """
            try await Task.sleep(for: wait)
            try await Task.sleep(nanoseconds: 1_000_000)
            static let continuous = ViewClock(ContinuousClock())
            let start = ContinuousClock.now
            try await SuspendingClock().sleep(for: .seconds(1))
            """
        #expect(ClockUse.systemClockLines(in: source) == [1, 2, 3, 4, 5])
    }

    @Test("The system's clock as a parameter's default, a wait of no time and comments aren't uses of it")
    func notSystemClockUses() {
        let source = """
            clock: some Clock<Duration> = ContinuousClock(),
            clock: some Clock<Duration> = ContinuousClock()
            try await Task.sleep(for: .zero)
            /// Pass `ContinuousClock()`, or a test's clock.
            let clock = clock // try await Task.sleep(for: wait)
            """
        #expect(ClockUse.systemClockLines(in: source) == [])
    }

    // MARK: Reading the package

    /// The package's `Sources` folder.
    static func sources() -> URL {
        PackageLayoutTests.root.appending(path: "Sources")
    }

    /// Every line `find` finds in the package's Swift files under `sources`, as "<path>:<line>".
    static func lines(in sources: URL, _ find: (String) -> [Int]) throws -> [String] {
        var uses: [String] = []
        for path in try PackageLayout.files(in: sources).sorted() where path.hasSuffix(".swift") {
            let source = try String(contentsOf: sources.appending(path: path), encoding: .utf8)
            uses += find(source).map { "\(path):\($0)" }
        }
        return uses
    }
}

/// Finds code that reads or waits on a clock by hand, as `Stopwatch` does, and code that takes time from the system's
/// clock without one.
enum ClockUse {
    /// The numbers of the lines in `source`, from 1, that read or wait on a value named `clock`, leaving out comments.
    static func lines(in source: String) -> [Int] {
        lines(of: source) { code in
            code.contains("clock.") && code.contains(#/\bclock\.(now|sleep)\b/#)
        }
    }

    /// The numbers of the lines in `source`, from 1, that take time from the system's clock directly, leaving out
    /// comments and the system's clock as the default of a `clock: some Clock<Duration>` parameter: a `Task.sleep` for
    /// any time but none, and a `ContinuousClock` or `SuspendingClock` made or read in place.
    static func systemClockLines(in source: String) -> [Int] {
        lines(of: source) { code in
            // Most lines name neither, and are left before the slower patterns run.
            guard code.contains("Task.sleep") || code.contains("Clock") else { return false }
            let injected = #/clock: some Clock<Duration> = (Continuous|Suspending)Clock\(\)/#
            let code = String(code).replacing(injected, with: "")
            return code.contains(#/\bTask\.sleep\((?!for: \.zero\))/#)
                || code.contains(#/\b(Continuous|Suspending)Clock(\(\)|\.now\b)/#)
        }
    }

    /// The numbers of the lines in `source`, from 1, whose code outside comments `matches`.
    private static func lines(of source: String, where matches: (Substring) -> Bool) -> [Int] {
        source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line
            return matches(code) ? index + 1 : nil
        }
    }
}
