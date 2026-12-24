import Foundation
import Testing

/// Tests wait for a fact with NamusKitCoreTesting's `eventually`, which the suite's time limit ends, and check that
/// something didn't happen after its `settle`, the one settle window; NamusKitUI's drawn tests do both with
/// NamusKitUITesting's drawn waits, which draw the view again after each turn. Checked on every test run: a test
/// target that declares a wait of its own, a top-level function named `eventually`, `settle` or `waitUntil`, or that
/// turns the actor or draws again itself, with a `Task.yield()` or a loop of drawings, fails here rather than keeping
/// another copy with its own count of turns and its own way to end. A helper of a type, such as a harness that draws
/// before each check, waits through the shared waits. It reads every test target, so it sits with the highest level.
struct WaitUseTests {
    /// The test files that still turn the actor or draw again themselves, with how many lines the check finds in each.
    /// Each entry is work to do: whoever owns the file moves its waits onto the shared ones and deletes the entry. The
    /// check fails on an entry whose count no longer matches, so the list can't outlive the work.
    static let notMovedYet: [String: Int] = [
        "NamusKitSettingsUITests/Atoms/TestSupport.swift": 1,
        "NamusKitUITests/Organisms/Conversation/OfferEntryTests.swift": 3,
        "NamusKitUITests/Templates/Lists/GridTemplateTests+Paging.swift": 4
    ]

    @Test("Test targets wait on NamusKitCoreTesting's eventually and settle window, never on a copy of their own")
    func testsKeepNoWaitOfTheirOwn() throws {
        let tests = PackageLayoutTests.root.appending(path: "Tests")
        let copies = try ClockUseTests.lines(in: tests, WaitUse.copyLines(in:))
        #expect(copies == [])
    }

    /// The drawn tests' own loops of turns and drawings, left after the waits moved, counted turns rather than wait
    /// for what they checked, and nothing found them.
    @Test("Tests turn the actor and draw again only through the shared waits, but for the files listed to move")
    func testsTakeNoTurnsOfTheirOwn() throws {
        let tests = PackageLayoutTests.root.appending(path: "Tests")
        let turns = try ClockUseTests.lines(in: tests, WaitUse.turnLines(in:))
        let file = { (turn: String) in String(turn.prefix { $0 != ":" }) }
        #expect(turns.filter { Self.notMovedYet[file($0)] == nil } == [], "a test's own turns, by line")
        let listed = Dictionary(grouping: turns.map(file).filter { Self.notMovedYet[$0] != nil }) { $0 }
            .mapValues(\.count)
        // A checkout that holds only some test targets, such as a mirror of a few kits, holds only some listed files.
        let present = Self.notMovedYet.filter { path, _ in
            FileManager.default.fileExists(atPath: tests.appending(path: path).path(percentEncoded: false))
        }
        #expect(listed == present, "the turns each listed file still takes")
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

    @Test("A turn or a loop of drawings in a test's own flow is found, by line; work a task or a queue runs isn't")
    func turns() {
        // Line by line, in quotes, so this file's own lines aren't turns.
        let source = [
            "struct Sample {",
            "    func waits() async throws {",
            "        for _ in 0..<20 where !isDone {",
            "            await Task.yield()",
            "            stage.show(view)",
            "        }",
            "        for _ in 0..<4 {",
            "            await settle()",
            "            drawn.draw()",
            "        }",
            "        while !isDone { await Task.yield() }",
            "        func redrawAll() async {",
            "            await Task.yield()",
            "        }",
            "        repeat {",
            "            _ = renderer.cgImage",
            "        } while !isDone",
            "        for frame in frames {",
            "            stage.show(view(frame))",
            "        }",
            "        for _ in 0..<3 {",
            "            clock.advance(by: .seconds(1))",
            "            await outbox.settle()",
            "        }",
            "        await settle(drawn) { isDone }",
            "        let task = Task {",
            "            for _ in 0..<turns {",
            "                await Task.yield()",
            "            }",
            "        }",
            "        queue.enqueue { await Task.yield() }",
            "        // await Task.yield()",
            "        #expect(isDone, \"after await Task.yield()\")",
            "    }",
            "}"
        ].joined(separator: "\n")
        #expect(WaitUse.turnLines(in: source) == [3, 7, 11, 13, 15])
    }
}

/// Finds the waits a test target keeps of its own.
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

    /// The numbers of the lines in `source`, from 1, where a test turns the actor or draws again itself rather than
    /// through the shared waits: a loop that repeats with no value of its own (`for _ in`, `while` or `repeat`) and
    /// yields, waits out `settle` or draws again in its body (`redraw()`, `draw()`, `cgImage` or `show(_:)`), and a
    /// `Task.yield()` in no such loop. Work a test hands a task or a queue, which takes turns as the code under test
    /// does, isn't a wait, so a line inside a closure is left out, as are comments and text in quotes.
    ///
    /// It reads the package's own layout: a block's lines are indented below the line that opens it, and the brace
    /// that closes it begins a line at that line's indentation.
    static func turnLines(in source: String) -> [Int] {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        let repeating = #/\s*(?:for\s+_\s+in|while|repeat)\b/#
        // Most lines name no loop and no turn, and are left before the slower reading runs.
        let hints = ["Task.yield()", "for _ in", "while", "repeat"]
        var found: [Int] = []
        var loopEnd = -1
        for (index, raw) in lines.enumerated() where index > loopEnd && hints.contains(where: { raw.contains($0) }) {
            let line = code(of: raw)
            if line.prefixMatch(of: repeating) != nil {
                let end = blockEnd(from: index, in: lines)
                if lines[index...end].map(code(of:)).contains(where: turnsOrDraws), isTestFlow(at: index, in: lines) {
                    found.append(index + 1)
                    loopEnd = end
                }
            } else if let turn = line.firstRange(of: "Task.yield()"), !isInClosure(line[..<turn.lowerBound]),
                      isTestFlow(at: index, in: lines) {
                found.append(index + 1)
            }
        }
        return found
    }

    /// Whether `line` yields, waits out `settle` or draws again.
    private static func turnsOrDraws(_ line: Substring) -> Bool {
        line.contains("Task.yield()")
            || line.firstMatch(of: #/await\s+settle\(|\.(?:redraw|draw)\(\)|\.cgImage\b|\.show\(/#) != nil
    }

    /// Whether line `index` runs in a test's own flow, in its functions and statements, and not in a closure: each
    /// line that opens a block around it, the nearest above it indented less, opens a statement or a declaration.
    private static func isTestFlow(at index: Int, in lines: [Substring]) -> Bool {
        var inner = indentation(of: lines[index])
        for line in lines[..<index].reversed() {
            guard inner > 0 else { break }
            guard indentation(of: line) < inner, line.contains(where: { !$0.isWhitespace }) else { continue }
            if opensClosure(code(of: line)) {
                return false
            }
            inner = indentation(of: line)
        }
        return true
    }

    /// Whether the start of a line, `start`, leaves a closure open: the last brace it opens and doesn't close opens a
    /// closure, as `queue.enqueue { await` does.
    private static func isInClosure(_ start: Substring) -> Bool {
        var open: [String.Index] = []
        for index in start.indices where start[index] == "{" || start[index] == "}" {
            if start[index] == "{" {
                open.append(index)
            } else {
                _ = open.popLast()
            }
        }
        return open.last.map { opensClosure(start[...$0]) } ?? false
    }

    /// Whether `line` opens a closure: it ends with `{`, or with `in` after one, begins no statement and declares no
    /// function or type; and where it declares a name, it gives it one, as `let task = Task {` does.
    private static func opensClosure(_ line: Substring) -> Bool {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard code.hasSuffix("{") || (code.contains("{") && code.hasSuffix(" in")) else {
            return false
        }
        let statement = #/(?:}|(?:for|while|repeat|if|guard|else|do|catch|switch|case|default|defer)\b)/#
        let declaration = #/\b(?:func|init|deinit|subscript|struct|class|enum|actor|protocol|extension)\b/#
        let name = #/(?:@\w+\s+)*(?:(?:public|package|internal|fileprivate|private|static|lazy)\s+)*(?:var|let)\b/#
        if code.prefixMatch(of: statement) != nil || code.firstMatch(of: declaration) != nil {
            return false
        }
        return code.prefixMatch(of: name) == nil || code.contains(" = ")
    }

    /// The index of the line that closes the block line `index` opens: the next to begin with `}` at its indentation,
    /// or the line itself where the block closes on it.
    private static func blockEnd(from index: Int, in lines: [Substring]) -> Int {
        let opening = code(of: lines[index]).trimmingCharacters(in: .whitespaces)
        guard opening.hasSuffix("}") == false else { return index }
        let depth = indentation(of: lines[index])
        return lines.indices.dropFirst(index + 1).first { other in
            indentation(of: lines[other]) == depth && lines[other].dropFirst(depth).hasPrefix("}")
        } ?? index
    }

    /// How many spaces begin `line`.
    private static func indentation(of line: Substring) -> Int {
        line.prefix { $0 == " " }.count
    }

    /// `line` without its comment and the text in its quotes.
    private static func code(of line: Substring) -> Substring {
        let unquoted = line.replacing(#/"(?:[^"\\]|\\.)*"/#, with: "\"\"")
        return unquoted.firstRange(of: "//").map { unquoted[..<$0.lowerBound] } ?? unquoted
    }
}
