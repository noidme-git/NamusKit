import Foundation
import Testing

/// Every kit reads and waits on the clock it's given through Core's `Stopwatch`, the one type that erases a clock's
/// `Instant`, checked on every test run: a kit that keeps its own `sleep` or `elapsed` closure instead, under any name,
/// fails here rather than becoming another private copy.
///
/// Kits name the clock they're given `clock`, so the check looks for `clock.now` and `clock.sleep` outside comments. It
/// also looks for time taken from the system's clocks directly, which no test can move: `Task.sleep`, a
/// `ContinuousClock` or `SuspendingClock` made or read in place, and `Date()` or `Date.now`. The system's time comes in
/// only as the default of a `clock: some Clock<Duration>` or `now: @escaping @Sendable () -> Date` parameter, except in
/// previews, which show it as a person sees it, and in the few files listed with their reasons.
///
/// Tests wait on NamusKitCoreTesting's clocks, whose waits end when the test is cancelled at its time limit. A test
/// target that declares an instant of its own, the mark of a copied clock, fails here: a clock a test needs for one
/// purpose wraps that kit's `ManualClock` and keeps its `TestInstant`. It reads the whole package, every kit and every
/// test target, so it sits with the highest level.
struct ClockUseTests {
    /// The one file that reads and waits on a clock, relative to `Sources`.
    static let owner = "NamusKitCore/Atoms/Stopwatch.swift"

    /// The files that take time from the system's clock themselves, relative to `Sources`, each with why it may. A path
    /// ending in "/" stands for every file in that folder.
    ///
    /// Each entry is a decision: it goes once its file takes a clock, and the check fails on an entry no longer used.
    static let systemClockUsers: [String: String] = [
        "NamusKitAI/Organisms/OnDeviceModel.swift":
            "the system model's adapter: it dates a refusal's retry from the system's clock, and takes no now yet",
        "NamusKitCalls/Organisms/CallKitSystem.swift":
            "CallKit glue: it holds an Accept until shortly before CallKit's own timeout date, and takes no clock yet",
        "NamusKitCalls/Organisms/CallKitSystem+Delegate.swift":
            "CallKit glue: held calls come off hold a moment after the device's other call ends; it takes no clock yet",
        "NamusKitCore/Molecules/Log.swift":
            "the disabled log, which writes nothing, so never dates an entry",
        "NamusKitNotifications/Organisms/SystemNotificationScheduler.swift":
            "the system's scheduler: a trigger's date counts from the system's clock, which fires it",
        "NamusKitRealtime/Organisms/WebSocketConnection+Sockets.swift":
            "the date of the next attempt, which it waits for on its clock; it takes no now yet",
        "NamusKitUI/Atoms/Text/ArrivalFormatStyle.swift":
            "the day a format style counts from when it's given no now, as the system's date styles do",
        "NamusKitUI/Atoms/Values/Pasteboard.swift":
            "the system pasteboard's expiry date, which the system reads against its own clock",
        "NamusKitUI/Atoms/Values/ViewClock.swift":
            "the views' clock by default, which a test replaces through the environment",
        "NamusKitUI/Organisms/LoadedImage.swift":
            "the previews' image loader, whose slow load waits an hour so the loading state shows",
        "NamusKitUI/Pages/":
            "the gallery's samples, which show the system's time as a person sees it, as previews do"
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
            !Self.systemClockUsers.keys.contains { use.hasPrefix($0.hasSuffix("/") ? $0 : $0 + ":") }
        }
        #expect(uses == [])
    }

    @Test(
        "Every file listed still takes time from the system's clock",
        arguments: ClockUseTests.systemClockUsers.keys.sorted()
    )
    func everyListedFileStillUsesTheSystemClock(path: String) throws {
        let kit = Self.sources().appending(path: String(path.prefix { $0 != "/" }))
        // A kit the package doesn't hold is left alone, as in a copy of the package with only some kits.
        guard FileManager.default.fileExists(atPath: kit.path(percentEncoded: false)) else { return }
        let location = Self.sources().appending(path: path)
        let isUsed = path.hasSuffix("/")
            ? try Self.lines(in: location, ClockUse.systemClockLines(in:)).isEmpty == false
            : ClockUse.systemClockLines(in: try String(contentsOf: location, encoding: .utf8)).isEmpty == false
        #expect(isUsed, "\(path) takes a clock now: remove its entry")
    }

    @Test("Test targets wait on NamusKitCoreTesting's clocks, never on a copy of their own")
    func testsKeepNoClockOfTheirOwn() throws {
        let tests = PackageLayoutTests.root.appending(path: "Tests")
        let copies = try Self.lines(in: tests, ClockUse.instantDeclarationLines(in:))
        #expect(copies == [])
    }

    // MARK: The check

    @Test("Reading the clock and waiting on it are found, by line")
    func readsAndWaits() {
        let source = """
            let start = clock.now
            sleep = { try await clock.sleep(for: $0) }
            try await clock.sleep(until: deadline, tolerance: nil)
            let deadline = self.clock.now.advanced(by: timeout)
            """
        #expect(ClockUse.lines(in: source) == [1, 2, 3, 4])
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

    @Test("Waiting on the system's clock, making or reading one in place, and reading the date are found, by line")
    func systemClockUses() {
        let source = """
            try await Task.sleep(for: wait)
            try await Task.sleep(nanoseconds: 1_000_000)
            static let continuous = ViewClock(ContinuousClock())
            let start = ContinuousClock.now.advanced(by: .seconds(1))
            try await SuspendingClock().sleep(for: .seconds(1))
            let today = calendar.startOfDay(for: now ?? Date())
            let retry = Date.now.addingTimeInterval(delay)
            """
        #expect(ClockUse.systemClockLines(in: source) == [1, 2, 3, 4, 5, 6, 7])
    }

    @Test("The system's time as a parameter's default or in a preview, a wait of no time and comments aren't uses")
    func notSystemClockUses() {
        let source = """
            clock: some Clock<Duration> = ContinuousClock(),
            clock: some Clock<Duration> = ContinuousClock()
            now: @escaping @Sendable () -> Date = { Date() },
            try await Task.sleep(for: .zero)
            let start = Date(timeIntervalSince1970: 0)
            /// Pass `ContinuousClock()`, or a test's clock.
            let clock = clock // try await Task.sleep(for: wait)
            #Preview {
                @Previewable @State var start = Date.now
                Countdown(start)
            }
            """
        #expect(ClockUse.systemClockLines(in: source) == [])
    }

    @Test("A preview ends with its closing brace, and the system's time after it is found")
    func previewsEnd() {
        let source = """
            #Preview {
                Countdown(Date.now)
            }

            let start = Date.now
            """
        #expect(ClockUse.systemClockLines(in: source) == [5])
    }

    @Test("A type that conforms to InstantProtocol is found, by line; a constraint, an alias or a comment isn't one")
    func instantDeclarations() {
        // Line by line, so this file's own lines don't read as declarations.
        let source = [
            "struct TestInstant: InstantProtocol {",
            "    struct Instant: InstantProtocol {",
            "public struct Moment: Hashable, InstantProtocol, Sendable {",
            "@usableFromInline struct Tick: InstantProtocol {",
            "extension Ticker.Moment: InstantProtocol {}",
            "typealias Instant = TestInstant",
            "struct Measured<Moment: InstantProtocol> {",
            "func elapsed<Moment: InstantProtocol>(since start: Moment) -> Duration {",
            "/// Each clock's `Instant` conforms to `InstantProtocol`.",
            "// struct Copy: InstantProtocol {",
            #"let note = "struct Copy: InstantProtocol {}""#
        ].joined(separator: "\n")
        #expect(ClockUse.instantDeclarationLines(in: source) == [1, 2, 3, 4, 5])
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
            code.contains("clock.") && matches(code, anyOf: [#/\bclock\.(?:now|sleep)\b/#])
        }
    }

    /// The numbers of the lines in `source`, from 1, that take time from the system's clock directly: a `Task.sleep`
    /// for any time but none, a `ContinuousClock` or `SuspendingClock` made or read in place, and `Date()` or
    /// `Date.now`. It leaves out comments, previews, and the system's time as the default of a parameter that takes a
    /// clock, `clock: some Clock<Duration>`, or the date, `now: @escaping @Sendable () -> Date`.
    static func systemClockLines(in source: String) -> [Int] {
        lines(of: withoutPreviews(source)) { code in
            // Most lines name none of them, and are left before the slower patterns run.
            guard code.contains("Task.sleep") || code.contains("Clock") || code.contains("Date") else { return false }
            let code = String(code)
                .replacing(#/clock: some Clock<Duration> = (Continuous|Suspending)Clock\(\)/#, with: "")
                .replacing("now: @escaping @Sendable () -> Date = { Date() }", with: "")
            return matches(code[...], anyOf: [
                #/\bTask\.sleep\((?!for: \.zero\))/#,
                #/\b(?:Continuous|Suspending)Clock(?:\(\)|\.now\b)/#,
                #/\bDate(?:\(\)|\.now\b)/#
            ])
        }
    }

    /// The numbers of the lines in `source`, from 1, that declare a type, or extend one, to conform to
    /// `InstantProtocol`: a clock's own instant, where a test's clock is a copy. A declaration begins its line, after
    /// any attributes and modifiers, so comments and text in quotes aren't ones.
    static func instantDeclarationLines(in source: String) -> [Int] {
        let declaration = #/
            \s* (?:@\w+ \s+)* (?:(?:public|package|internal|fileprivate|private|final) \s+)*
            (?:struct|class|enum|actor|extension) \s+ [\w.]+ (?:<[^>]*>)? \s* : [^{]* \bInstantProtocol\b
            /#
        return lines(of: source) { code in
            code.contains("InstantProtocol") && code.prefixMatch(of: declaration) != nil
        }
    }

    /// Whether `code` holds a match of one of `patterns`, whose word boundaries fall wherever a letter or digit meets
    /// anything else: after `now` in `Date.now.addingTimeInterval`, too, which the Unicode rules read as one word.
    private static func matches(_ code: Substring, anyOf patterns: [Regex<Substring>]) -> Bool {
        patterns.contains { code.contains($0.wordBoundaryKind(.simple)) }
    }

    /// `source` with the lines of each `#Preview` blanked, so the others keep their numbers: a preview starts its first
    /// line and ends at the closing brace that starts a line.
    private static func withoutPreviews(_ source: String) -> String {
        var isInPreview = false
        var kept: [Substring] = []
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            isInPreview = isInPreview || line.hasPrefix("#Preview")
            kept.append(isInPreview ? "" : line)
            isInPreview = isInPreview && line.hasPrefix("}") == false
        }
        return kept.joined(separator: "\n")
    }

    /// The numbers of the lines in `source`, from 1, whose code outside comments `matches`.
    private static func lines(of source: String, where matches: (Substring) -> Bool) -> [Int] {
        source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line
            return matches(code) ? index + 1 : nil
        }
    }
}
