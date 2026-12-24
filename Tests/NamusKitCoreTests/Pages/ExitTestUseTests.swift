import Foundation
import Testing

/// Exit tests run only on the Mac. An exit test runs its body in a process of its own, which a test on iOS can't
/// start, so there the macro is unavailable and one outside `#if os(macOS)` stops the iOS build of the whole suite,
/// which the release gate runs before a tag. Checked on every test run, on the Mac: a test target with an exit test
/// outside that guard fails here, rather than at the gate. It reads every test target, so it sits with the highest
/// level.
struct ExitTestUseTests {
    @Test("Every exit test sits inside #if os(macOS), as only the Mac runs them")
    func exitTestsAreMacOnly() throws {
        let tests = PackageLayoutTests.root.appending(path: "Tests")
        let unguarded = try ClockUseTests.lines(in: tests, ExitTestUse.unguardedLines(in:))
        #expect(unguarded == [])
    }

    @Test("An exit test outside #if os(macOS) is found, by line; one inside it, at any depth, or in a comment isn't")
    func unguarded() {
        // The call is put together, so this file's own lines hold none.
        let exitTest = "await #expect(processExits" + "With: .failure) { _ = Policy(limit: -1) }"
        let source = [
            exitTest,
            "#if os(macOS)",
            exitTest,
            "#if DEBUG",
            exitTest,
            "#endif",
            "#else",
            exitTest,
            "#endif",
            "#if DEBUG",
            exitTest,
            "#elseif os(macOS)",
            exitTest,
            "#endif",
            "// " + exitTest,
            "#if os(iOS)",
            "#else",
            exitTest,
            "#endif"
        ].joined(separator: "\n")
        #expect(ExitTestUse.unguardedLines(in: source) == [1, 8, 11, 18])
    }
}

/// Finds the exit tests a test target runs outside `#if os(macOS)`.
enum ExitTestUse {
    /// The numbers of the lines in `source`, from 1, whose code outside comments starts an exit test, with no
    /// `#if os(macOS)` or `#elseif os(macOS)` branch around it. Only that spelling counts as the guard, so every test
    /// target keeps its exit tests off iOS the same way.
    static func unguardedLines(in source: String) -> [Int] {
        // The start of an exit test: `#expect` or `#require` given the exit it expects.
        let exitTest = #/\#(?:expect|require)\(processExitsWith:/#
        // One entry for each conditional block the line is in, innermost last: whether its branch is the Mac's.
        var branches: [Bool] = []
        var unguarded: [Int] = []
        for (index, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line
            let directive = code.trimmingCharacters(in: .whitespaces)
            if let condition = directive.firstMatch(of: #/^#if\s+(.+)$/#)?.output.1 {
                branches.append(isMac(condition))
            } else if let condition = directive.firstMatch(of: #/^#elseif\s+(.+)$/#)?.output.1, !branches.isEmpty {
                branches[branches.count - 1] = isMac(condition)
            } else if directive == "#else", !branches.isEmpty {
                branches[branches.count - 1] = false
            } else if directive == "#endif" {
                _ = branches.popLast()
            } else if code.contains(exitTest), !branches.contains(true) {
                unguarded.append(index + 1)
            }
        }
        return unguarded
    }

    /// Whether `condition`, a conditional block's, is the Mac's alone.
    private static func isMac(_ condition: Substring) -> Bool {
        condition.trimmingCharacters(in: .whitespaces) == "os(macOS)"
    }
}
