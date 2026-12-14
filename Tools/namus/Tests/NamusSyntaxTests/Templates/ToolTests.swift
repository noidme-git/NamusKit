import Testing
@testable import namus

/// The tool, wired: a command line read and run, with the exit status of each outcome.
struct ToolTests {
    let files = MemoryFileSystem([
        "good/A.nms": "type A {\n  id: id plain\n}\n",
        "bad/B.nms": "type B {\n  id id plain\n}\n"
    ])

    @Test func checkRunsTheCommandAndGivesItsStatus() {
        #expect(Tool.run(["check", "good"], fileSystem: files).status == 0)
        #expect(Tool.run(["check", "--json", "good", "bad"], fileSystem: files).status == 1)
    }

    @Test func helpPrintsTheUsage() {
        #expect(Tool.run(["help"], fileSystem: files)
            == CommandResult(output: Invocation.usage, errorOutput: "", status: 0))
    }

    @Test func aCommandLineTheToolCantReadPrintsWhyAndTheUsage() {
        #expect(Tool.run(["check"], fileSystem: files) == CommandResult(
            output: "", errorOutput: "namus: `check` needs a folder or a file\n" + Invocation.usage, status: 2))
    }
}
