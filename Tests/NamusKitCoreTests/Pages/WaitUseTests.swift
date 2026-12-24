import Foundation
import Testing

/// Tests wait for a fact with NamusKitCoreTesting's `eventually`, which the suite's time limit ends, and check that
/// something didn't happen after its `settle`, the one settle window, checked on every test run: a test target that
/// declares a wait of its own, a top-level function named `eventually`, `settle` or `waitUntil`, fails here rather than
/// keeping another copy with its own count of turns and its own way to end. A helper of a type, such as a harness that
/// draws before each check, waits through those two. It reads every test target, so it sits with the highest level.
struct WaitUseTests {
    @Test("Test targets wait on NamusKitCoreTesting's eventually and settle window, never on a copy of their own")
    func testsKeepNoWaitOfTheirOwn() throws {
        let tests = PackageLayoutTests.root.appending(path: "Tests")
        let copies = try ClockUseTests.lines(in: tests, WaitUse.copyLines(in:))
        #expect(copies == [])
    }

    @Test("A wait declared at the top level is found, by line; a type's helper, a call and a comment aren't copies")
    func copies() {
        // Line by line, so this file's own lines don't read as declarations.
        let source = [
            "@MainActor",
            "func eventually(_ condition: @MainActor () -> Bool) async -> Bool {",
            "func settle() async {",
            "@MainActor func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {",
            "private func settle(turns: Int) async {",
            "    func settle() {",
            "    mutating func settle() {",
            "#expect(await eventually { model.isReady })",
            "await settle()",
            "/// Like `func eventually(_:)`.",
            "// func settle() async {",
            "func eventuallyLoaded() async {"
        ].joined(separator: "\n")
        #expect(WaitUse.copyLines(in: source) == [2, 3, 4, 5])
    }
}

/// Finds the waits a test target declares of its own.
enum WaitUse {
    /// The numbers of the lines in `source`, from 1, that declare a top-level function named `eventually`, `settle` or
    /// `waitUntil`: a declaration begins its line, after any attributes and modifiers, so a type's own helper,
    /// indented, and comments aren't ones.
    static func copyLines(in source: String) -> [Int] {
        let declaration = #/
            (?:@\w+ \s+)* (?:(?:public|package|internal|fileprivate|private|nonisolated) \s+)*
            func \s+ (?:eventually|settle|waitUntil) \s* [<(]
            /#
        return source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            line.contains("func") && line.prefixMatch(of: declaration) != nil ? index + 1 : nil
        }
    }
}
