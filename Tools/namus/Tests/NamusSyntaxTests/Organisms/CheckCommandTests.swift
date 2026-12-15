import Foundation
import Testing
@testable import namus

/// `namus check`: each folder given checked as a project, each source file given read for its syntax, and what is
/// wrong reported (spec 7.9, 7.10), with an exit status that says whether anything is wrong.
struct CheckCommandTests {
    /// The folders of the 1.0 examples, each a project.
    static let examples: [String] = {
        let folder = Specification.folder.appending(path: "examples")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted()
    }()

    /// A small project whose screen reads a name nothing declares.
    private static let project = SmallProject.files(in: "shop/").merging([
        "shop/Home.nms": "screen Home() {\n  state count: integer plain = 0\n\n  if cuont > 0 {\n"
            + "    Text(verbatim(\"Some\"))\n  }\n}\n"
    ]) { $1 }

    @Test func theExamplesIncludeTheShop() {
        // So the test below can't pass by running over no example.
        #expect(Self.examples.contains("shop"))
    }

    @Test(arguments: examples)
    func everyExampleChecksClean(example: String) {
        let folder = Specification.folder.appending(path: "examples/\(example)").path
        let result = CheckCommand(fileSystem: LocalFileSystem()).run(paths: [folder], json: false)
        #expect(result == CommandResult(output: "", errorOutput: "", status: 0))
    }

    @Test func aFolderIsCheckedAsAProjectAndReportedFromItsRoot() {
        let result = CheckCommand(fileSystem: MemoryFileSystem(Self.project)).run(paths: ["shop"], json: false)
        #expect(result.output.hasPrefix("Home.nms:4:6: error N0407 unknownName: Nothing is named `cuont` here."))
        #expect(result.output.split(separator: "\n").count == 1)
        #expect(result.status == 1)
    }

    @Test func aProjectAmongSeveralPathsIsReportedUnderItsPath() {
        var files = Self.project
        files["notes/A.nms"] = "screen A() {\n  Text(cuont)\n}\n"
        let result = CheckCommand(fileSystem: MemoryFileSystem(files)).run(paths: ["shop/", "notes/A.nms"], json: false)
        #expect(result.output.hasPrefix("shop/Home.nms:4:6: error N0407 unknownName:"))
        #expect(result.output.split(separator: "\n").count == 1)
    }

    @Test func aSourceFileGivenAloneIsReadForItsSyntaxOnly() {
        let files = MemoryFileSystem(["notes/A.nms": "screen A() {\n  Text(cuont)\n}\n"])
        let result = CheckCommand(fileSystem: files).run(paths: ["notes/A.nms"], json: false)
        #expect(result == CommandResult(output: "", errorOutput: "", status: 0))
    }

    @Test func aFolderReportsEachFilesReadingErrorAndAFileAProjectNeverHolds() {
        let files = MemoryFileSystem([
            "shop/app.nms": "app Shop {\n  edition: 1\n}\n",
            "shop/screens/Home.nms": "screen Home() {\n  state count integer plain = 0\n}\n",
            "shop/screens/Cart.nms": "screen Cart() {\n  title: \"Cart\" bottom {\n  }\n}\n",
            "shop/screens/notes.txt": "not a source file {",
            "shop/.drafts/Broken.nms": "screen {"
        ])
        let result = CheckCommand(fileSystem: files).run(paths: ["shop"], json: false)
        #expect(result.output == """
            app.nms:1:5: error N0403 missingProperty: The manifest has neither a `root` nor `tab` entries. Add one \
            of them.
            app.nms:1:5: error N0403 missingProperty: The manifest has no `locales`. Add it.
            app.nms:1:5: error N0403 missingProperty: The manifest has no `sourceLocale`. Add it.
            app.nms:1:5: error N0403 missingProperty: The manifest has no `stringTable`. Add it.
            app.nms:1:5: error N0403 missingProperty: The manifest has no `theme`. Add it.
            screens/Cart.nms:2:17: error N1036 missingLineBreak: Two items on one line: `bottom` starts another. \
            Put each on its own line.
            screens/Home.nms:2:15: error N1030 unexpectedToken: Expected `:`, found `integer`.
            screens/notes.txt: error N0202 unexpectedFile: A project holds source files (`.nms`) and the resource \
            files of the 0.1 format, and this is neither: remove it, or move it out of the project's folder.

            """)
        #expect(result.errorOutput == "")
        #expect(result.status == 1)
    }

    @Test func theFilesOfSeveralPathsAreReportedUnderThePathsAsGiven() {
        // With one folder, the project's folder, a file's path is its path from it (7.1). With several, the
        // folder's path as given comes first, so two folders' files never share a name.
        let broken = "screen A() {\n  state 5: integer plain = 0\n}\n"
        let files = MemoryFileSystem(["shop/app.nms": broken, "blog/app.nms": broken, "notes/A.nms": broken])
        let result = CheckCommand(fileSystem: files).run(paths: ["shop", "blog/", "notes/A.nms"], json: false)
        #expect(result.output == """
            blog/app.nms:2:9: error N1030 unexpectedToken: Expected a name after `state`, found `5`.
            notes/A.nms:2:9: error N1030 unexpectedToken: Expected a name after `state`, found `5`.
            shop/app.nms:2:9: error N1030 unexpectedToken: Expected a name after `state`, found `5`.

            """)
    }

    @Test func jsonHoldsEveryDiagnosticAsAnObject() {
        let files = MemoryFileSystem(["A.nms": "screen A() {\n  state 5: integer plain = 0\n}\n"])
        let result = CheckCommand(fileSystem: files).run(paths: ["A.nms"], json: true)
        #expect(result.output == """
            {
              "diagnostics": [
                {
                  "code": "N1030",
                  "name": "unexpectedToken",
                  "severity": "error",
                  "file": "A.nms",
                  "span": { "start": 21, "end": 22, "line": 2, "column": 9 },
                  "rule": "5.12",
                  "found": "5",
                  "message": "Expected a name after `state`, found `5`."
                }
              ]
            }

            """)
        #expect(result.status == 1)
    }

    @Test func aCleanRunPrintsNoTextAndAnEmptyJSONList() {
        let files = MemoryFileSystem(["lib/shop.nms": "type Item {\n  id: id plain\n}\n"])
        let command = CheckCommand(fileSystem: files)
        #expect(command.run(paths: ["lib/shop.nms"], json: false)
            == CommandResult(output: "", errorOutput: "", status: 0))
        #expect(command.run(paths: ["lib/shop.nms"], json: true)
            == CommandResult(output: "{\n  \"diagnostics\": []\n}\n", errorOutput: "", status: 0))
    }

    @Test func aFileWithASyntaxErrorReportsItsFirstErrorOnly() {
        // A file being typed: an open `{` and an unfinished line. The unclosed bracket is found at the end of the
        // file but points at the bracket, so the order of a list (7.4) would put it before the error found first.
        let files = MemoryFileSystem(["A.nms": "screen A() {\n  state x integer\n"])
        let result = CheckCommand(fileSystem: files).run(paths: ["A.nms"], json: false)
        #expect(result.output == "A.nms:2:11: error N1030 unexpectedToken: Expected `:`, found `integer`.\n")
        #expect(result.status == 1)
    }

    @Test func aFileGivenByItsPathIsReportedByThatPath() {
        let files = MemoryFileSystem(["shop/screens/Home.nms": "screen Home() {\n  state 5: integer plain = 0\n}\n"])
        let result = CheckCommand(fileSystem: files).run(paths: ["shop/screens/Home.nms"], json: false)
        #expect(result.output.hasPrefix("shop/screens/Home.nms:2:9: error N1030"))
    }

    @Test func aValueCheckIsAnError() {
        let files = MemoryFileSystem(["A.nms": "screen A() {\n  state big: integer plain = 9007199254740993\n}\n"])
        let result = CheckCommand(fileSystem: files).run(paths: ["A.nms"], json: false)
        #expect(result.output.hasPrefix("A.nms:2:30: error N1021 numberOutOfRange:"))
        #expect(result.status == 1)
    }

    @Test func aFileOverTheLimitIsRefusedFromItsFirstBytes() {
        let files = MemoryFileSystem(bytes: ["Big.nms": Array(repeating: UInt8(ascii: " "), count: 200_000)])
        let result = CheckCommand(fileSystem: files).run(paths: ["Big.nms"], json: false)
        #expect(result.output.contains("error N1002 fileTooLarge"))
        #expect(result.status == 1)
    }

    @Test(arguments: [
        ("Missing.nms", "namus: no such file or folder: Missing.nms\n"),
        ("shop/notes.txt", "namus: shop/notes.txt is not a source file: its name doesn't end in .nms\n")
    ])
    func aPathTheCommandCantReadIsAUsageError(path: String, message: String) {
        let files = MemoryFileSystem(["shop/notes.txt": "notes", "shop/A.nms": "type A {\n}\n"])
        let result = CheckCommand(fileSystem: files).run(paths: ["shop", path], json: false)
        #expect(result == CommandResult(output: "", errorOutput: message, status: 2))
    }
}
