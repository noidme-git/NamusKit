import Foundation
import Testing
@testable import namus

/// `namus fmt`: every source file under the paths given put in the canonical format, or with `--check` reported when
/// it isn't (spec 6.1, 6.12), with an exit status that says whether anything was reported.
struct FormatCommandTests {
    @Test func everyExampleIsInTheCanonicalFormat() throws {
        // `namus fmt --check` over the whole examples folder reports nothing: every source file of every example
        // is already canonical.
        let folder = Specification.folder.appending(path: "examples")
        let sources = try #require(FileManager.default.enumerator(atPath: folder.path)).compactMap { $0 as? String }
            .filter { $0.hasSuffix(".nms") }
        #expect(sources.count >= 4)
        let result = FormatCommand(fileSystem: LocalFileSystem()).run(paths: [folder.path], check: true, json: false)
        #expect(result == CommandResult(output: "", errorOutput: "", status: 0))
    }

    @Test func aFileNotInTheFormatIsWrittenInIt() {
        let files = MemoryFileSystem([
            "shop/A.nms": "screen A( ) {\n  title :\"A\"\n}\n",
            "shop/screens/B.nms": "screen B() {\r\n  title: \"B\"\r\n}",
            "shop/notes.txt": "screen C( ) {}"
        ])
        let result = FormatCommand(fileSystem: files).run(paths: ["shop"], check: false, json: false)
        #expect(result == CommandResult(output: "", errorOutput: "", status: 0))
        #expect(files.text(of: "shop/A.nms") == "screen A() {\n  title: \"A\"\n}\n")
        #expect(files.text(of: "shop/screens/B.nms") == "screen B() {\n  title: \"B\"\n}\n")
        #expect(files.text(of: "shop/notes.txt") == "screen C( ) {}")
    }

    @Test func aFileInTheFormatIsNotWritten() {
        // Each file's writes are refused, so only a file the command writes is reported.
        let canonical = MemoryFileSystem(["A.nms": "screen A() {\n  title: \"A\"\n}\n"], refusingWritesTo: ["A.nms"])
        #expect(FormatCommand(fileSystem: canonical).run(paths: ["A.nms"], check: false, json: false)
            == CommandResult(output: "", errorOutput: "", status: 0))
        let written = MemoryFileSystem(["A.nms": "screen A( ) {\n  title: \"A\"\n}\n"], refusingWritesTo: ["A.nms"])
        #expect(FormatCommand(fileSystem: written).run(paths: ["A.nms"], check: false, json: false)
            == CommandResult(output: "", errorOutput: "namus: can't write A.nms: the disk refused it\n", status: 2))
    }

    @Test func aFileThatCantBeWrittenIsReportedAndTheRunGoesOn() {
        // B's write is refused: A's error is still reported, C is still written, and the status says a write failed.
        let files = MemoryFileSystem([
            "shop/A.nms": "screen A( ) {\n  state x integer\n}\n",
            "shop/B.nms": "screen B( ) {}\n",
            "shop/C.nms": "screen C( ) {}\n"
        ], refusingWritesTo: ["shop/B.nms"])
        let result = FormatCommand(fileSystem: files).run(paths: ["shop"], check: false, json: false)
        #expect(result == CommandResult(
            output: "A.nms:2:11: error N1030 unexpectedToken: Expected `:`, found `integer`.\n",
            errorOutput: "namus: can't write shop/B.nms: the disk refused it\n",
            status: 2))
        #expect(files.text(of: "shop/A.nms") == "screen A( ) {\n  state x integer\n}\n")
        #expect(files.text(of: "shop/B.nms") == "screen B( ) {}\n")
        #expect(files.text(of: "shop/C.nms") == "screen C() {}\n")
    }

    @Test func aFileAnEditorSavedAfterItWasReadKeepsTheEditorsText() {
        // The canonical form of the text read would replace the text the editor saved since, so the write is refused.
        let saved = "screen A( ) {\n  title: \"Saved\"\n}\n"
        let files = MemoryFileSystem(["A.nms": "screen A( ) {}\n"], savedAfterRead: ["A.nms": saved])
        let result = FormatCommand(fileSystem: files).run(paths: ["A.nms"], check: false, json: false)
        #expect(result == CommandResult(
            output: "", errorOutput: "namus: can't write A.nms: it changed while it was formatted\n", status: 2))
        #expect(files.text(of: "A.nms") == saved)
    }

    @Test func checkReportsTheFirstLineThatDiffersAndWritesNothing() {
        let written = "screen A() {\n  title: \"A\"\n    body {\n  }\n}\n"
        let files = MemoryFileSystem(["shop/A.nms": written])
        let result = FormatCommand(fileSystem: files).run(paths: ["shop"], check: true, json: false)
        #expect(result == CommandResult(
            output: "A.nms:3:1: error N1050 notFormatted: The file is not in the canonical format. Run `namus fmt`.\n",
            errorOutput: "", status: 1))
        #expect(files.text(of: "shop/A.nms") == written)
    }

    @Test func checkNamesEachFileThatWouldChangeInOrderAndWritesNothing() throws {
        let files = MemoryFileSystem([
            "shop/A.nms": "screen A( ) {}\n",
            "shop/B.nms": "screen B() {}\n",
            "shop/screens/C.nms": "type C {\n id: id plain\n}\n"
        ])
        let before = files.files
        let text = FormatCommand(fileSystem: files).run(paths: ["shop"], check: true, json: false)
        #expect(text == CommandResult(
            output: "A.nms:1:1: error N1050 notFormatted: The file is not in the canonical format. Run `namus fmt`.\n"
                + "screens/C.nms:2:1: error N1050 notFormatted: The file is not in the canonical format. Run "
                + "`namus fmt`.\n",
            errorOutput: "", status: 1))
        let json = FormatCommand(fileSystem: files).run(paths: ["shop"], check: true, json: true)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.output.utf8)) as? [String: Any])
        let reported = try #require(object["diagnostics"] as? [[String: Any]])
        #expect(reported.compactMap { $0["file"] as? String } == ["A.nms", "screens/C.nms"])
        #expect(reported.compactMap { $0["code"] as? String } == ["N1050", "N1050"])
        #expect(json.status == 1)
        #expect(files.files == before)
    }

    @Test func checkWritesN1050AsJSON() {
        let files = MemoryFileSystem(["A.nms": "screen A() {\n  title :\"A\"\n}\n"])
        let result = FormatCommand(fileSystem: files).run(paths: ["A.nms"], check: true, json: true)
        #expect(result.output == """
            {
              "diagnostics": [
                {
                  "code": "N1050",
                  "name": "notFormatted",
                  "severity": "error",
                  "file": "A.nms",
                  "span": { "start": 13, "end": 25, "line": 2, "column": 1 },
                  "rule": "6.1",
                  "message": "The file is not in the canonical format. Run `namus fmt`."
                }
              ]
            }

            """)
        #expect(result.status == 1)
    }

    @Test(arguments: [false, true])
    func aFileWithAnErrorIsReportedAndLeftAsItIs(check: Bool) {
        let written = "screen A( ) {\n  state x integer\n}\n"
        let files = MemoryFileSystem(["A.nms": written])
        let result = FormatCommand(fileSystem: files).run(paths: ["A.nms"], check: check, json: false)
        #expect(result == CommandResult(
            output: "A.nms:2:11: error N1030 unexpectedToken: Expected `:`, found `integer`.\n", errorOutput: "",
            status: 1))
        #expect(files.text(of: "A.nms") == written)
    }

    @Test func aPathTheCommandCantReadStopsTheRunBeforeAnythingIsWritten() {
        let files = MemoryFileSystem(["A.nms": "screen A( ) {}\n"])
        let result = FormatCommand(fileSystem: files).run(paths: ["A.nms", "Missing.nms"], check: false, json: false)
        #expect(result == CommandResult(output: "", errorOutput: "namus: no such file or folder: Missing.nms\n",
                                        status: 2))
        #expect(files.text(of: "A.nms") == "screen A( ) {}\n")
    }

    // MARK: - The command line

    @Test func fmtTakesCheckAndJSONInAnyOrder() {
        #expect(Invocation.reading(["fmt", "shop"]) == .success(.format(paths: ["shop"], check: false, json: false)))
        #expect(Invocation.reading(["fmt", "--json", "shop", "--check", "A.nms"])
            == .success(.format(paths: ["shop", "A.nms"], check: true, json: true)))
        #expect(Invocation.reading(["fmt", "--", "--check"])
            == .success(.format(paths: ["--check"], check: false, json: false)))
        #expect(Invocation.usage.contains("namus fmt [--check] [--json] <folder or file>..."))
    }

    @Test(arguments: [
        (["fmt"], "`fmt` needs a folder or a file"),
        (["fmt", "--write", "shop"], "unknown option: --write"),
        (["check", "--check", "shop"], "unknown option: --check")
    ])
    func aFmtCommandLineTheToolCantReadSaysWhy(arguments: [String], message: String) {
        #expect(Invocation.reading(arguments) == .failure(UsageError(message: message)))
    }

    @Test func theToolRunsFmtAndGivesItsStatus() {
        let files = MemoryFileSystem([
            "good/A.nms": "type A {\n  id: id plain\n}\n",
            "bad/B.nms": "type B {\n id: id plain\n}\n"
        ])
        #expect(Tool.run(["fmt", "--check", "good"], fileSystem: files).status == 0)
        #expect(Tool.run(["fmt", "--check", "good", "bad"], fileSystem: files).status == 1)
        #expect(Tool.run(["fmt", "bad"], fileSystem: files).status == 0)
        #expect(Tool.run(["fmt", "--check", "bad"], fileSystem: files).status == 0)
    }

    @Test func aFileWithNoCanonicalFormIsReportedAndLeftAsItIs() {
        // Printed in 6.7's order, the clause that ends with `<=` would take the next member as its operands (spec
        // question 11), so the file has no canonical form that keeps it: N1054, and the file isn't written.
        let written = "prompt summary() -> string plain {\n  instructions \"Write one line.\"\n  never length <=\n}\n"
        let files = MemoryFileSystem(["A.nms": written])
        let result = FormatCommand(fileSystem: files).run(paths: ["A.nms"], check: false, json: false)
        #expect(result.output.hasPrefix("A.nms:1:34: error N1054 notFormattable: "))
        #expect(result.errorOutput == "")
        #expect(result.status == 1)
        #expect(files.text(of: "A.nms") == written)
    }
}
