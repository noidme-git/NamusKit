import Foundation
import Testing
@testable import namus

/// The disk adapter: links are read as what they name, but a folder is never listed through a link inside a folder,
/// so a link that loops back can't make the command read forever.
struct LocalFileSystemTests {
    /// A folder of its own under the temporary folder, holding a project with no error, removed when the test ends.
    private static func withFolder(_ body: (String) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "namus-tool-\(UUID().uuidString)").path
        for inner in ["/shop/screens", "/shop/themes"] {
            try FileManager.default.createDirectory(atPath: folder + inner, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let files = SmallProject.files(in: "shop/").merging([
            "shop/Home.nms": "screen Home() {\n  body {\n    Text(verbatim(\"Home\"))\n  }\n}\n",
            "shop/screens/A.nms": "screen A() {\n  body {\n    Text(verbatim(\"A\"))\n  }\n}\n"
        ]) { $1 }
        for (path, text) in files {
            try Data(text.utf8).write(to: URL(filePath: folder + "/" + path))
        }
        try body(folder)
    }

    @Test func aFolderGivenThroughALinkIsRead() throws {
        try Self.withFolder { folder in
            let files = FileManager.default
            try files.createSymbolicLink(atPath: folder + "/linked", withDestinationPath: folder + "/shop")
            let result = CheckCommand(fileSystem: LocalFileSystem()).run(paths: [folder + "/linked"], json: true)
            #expect(result == CommandResult(output: "{\n  \"diagnostics\": []\n}\n", errorOutput: "", status: 0))
        }
    }

    @Test func aLinkInsideAFolderThatLoopsBackIsNotListed() throws {
        try Self.withFolder { folder in
            let files = FileManager.default
            try files.createSymbolicLink(atPath: folder + "/shop/screens/again", withDestinationPath: "..")
            let disk = LocalFileSystem()
            let entries = try disk.entries(ofFolder: folder + "/shop/screens")
            #expect(entries == ["A.nms"])
            #expect(CheckCommand(fileSystem: disk).run(paths: [folder + "/shop"], json: false).status == 0)
        }
    }

    @Test func aFileGivesAtMostTheBytesAskedFor() throws {
        try Self.withFolder { folder in
            let disk = LocalFileSystem()
            let bytes = try disk.bytes(of: folder + "/shop/screens/A.nms", upTo: 4)
            #expect(bytes == Array("scre".utf8))
            #expect(disk.kind(of: folder + "/shop/screens/A.nms") == .file)
            #expect(disk.kind(of: folder + "/shop") == .folder)
            #expect(disk.kind(of: folder + "/none") == nil)
        }
    }
}
