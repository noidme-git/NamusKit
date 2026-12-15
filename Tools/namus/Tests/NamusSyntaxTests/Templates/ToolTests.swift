import Testing
@testable import namus

/// The tool, wired: a command line read and run, with the exit status of each outcome.
struct ToolTests {
    let files = MemoryFileSystem([
        "good/A.nms": "type A {\n  id: id plain\n}\n",
        "bad/B.nms": "type B {\n  id id plain\n}\n"
    ])

    @Test func checkRunsTheCommandAndGivesItsStatus() {
        #expect(Tool.run(["check", "good/A.nms"], fileSystem: files).status == 0)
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

    @Test func anErrorLineShowsAPathOrAnOptionAsWritten() {
        // An escape, a line end or a bidi character in a name would act on the terminal that shows the line.
        #expect(Tool.run(["check", "good", "a\u{1B}[2K\n.nms"], fileSystem: files) == CommandResult(
            output: "", errorOutput: "namus: no such file or folder: aU+001B[2KU+000A.nms\n", status: 2))
        #expect(Tool.run(["check", "--\u{202E}json", "good"], fileSystem: files).errorOutput
            == "namus: unknown option: --U+202Ejson\n" + Invocation.usage)
    }
}
