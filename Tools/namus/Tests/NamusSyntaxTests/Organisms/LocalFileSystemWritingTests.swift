import Foundation
import Testing
@testable import namus

/// The disk adapter's writes: `namus fmt` writes a source file over in place, so the file keeps its permissions and
/// the links to it.
struct LocalFileSystemWritingTests {
    /// A folder of its own under the temporary folder, with `A.nms` in it, removed when the test ends.
    private static func withFolder(_ body: (String) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "namus-tool-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try Data("screen A( ) {\n  title :\"A long title\"\n}\n".utf8).write(to: URL(filePath: folder + "/A.nms"))
        try body(folder)
    }

    @Test func aWriteThroughALinkKeepsTheLinkTheFileAndItsPermissions() throws {
        try Self.withFolder { folder in
            let files = FileManager.default
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder + "/A.nms")
            try files.createSymbolicLink(atPath: folder + "/B.nms", withDestinationPath: folder + "/A.nms")
            try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder + "/B.nms")
            #expect(try String(contentsOfFile: folder + "/A.nms", encoding: .utf8) == "type A {}\n")
            #expect(try files.destinationOfSymbolicLink(atPath: folder + "/B.nms") == folder + "/A.nms")
            let permissions = try files.attributesOfItem(atPath: folder + "/A.nms")[.posixPermissions] as? Int
            #expect(permissions == 0o600)
        }
    }

    @Test func aWriteToAPathThatNamesNoFileFails() throws {
        try Self.withFolder { folder in
            #expect(throws: LocalFileSystem.Unwritable.self) {
                try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder + "/Missing.nms")
            }
            #expect(throws: LocalFileSystem.Unwritable.self) {
                try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder)
            }
            #expect(!FileManager.default.fileExists(atPath: folder + "/Missing.nms"))
        }
    }

    @Test func theCommandWritesAFileOnTheDiskInTheFormat() throws {
        try Self.withFolder { folder in
            let result = FormatCommand(fileSystem: LocalFileSystem()).run(paths: [folder], check: false, json: false)
            let text = try String(contentsOfFile: folder + "/A.nms", encoding: .utf8)
            #expect(result == CommandResult(output: "", errorOutput: "", status: 0))
            #expect(text == "screen A() {\n  title: \"A long title\"\n}\n")
        }
    }
}
