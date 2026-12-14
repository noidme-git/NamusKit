import Foundation
import Testing
@testable import namus

/// The disk adapter's writes: `namus fmt` replaces a source file all at once, so a reader sees the old text or the
/// new, never part of one, and the file keeps its permissions and the links to it.
struct LocalFileSystemWritingTests {
    /// The text `A.nms` starts with.
    private static let written = "screen A( ) {\n  title :\"A long title\"\n}\n"

    /// A folder of its own under the temporary folder, with `A.nms` in it, removed when the test ends.
    private static func withFolder(_ body: (String) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "namus-tool-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try Data(written.utf8).write(to: URL(filePath: folder + "/A.nms"))
        try body(folder)
    }

    @Test func aWriteThroughALinkKeepsTheLinkTheFileAndItsPermissions() throws {
        try Self.withFolder { folder in
            let files = FileManager.default
            try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: folder + "/A.nms")
            try files.createSymbolicLink(atPath: folder + "/B.nms", withDestinationPath: folder + "/A.nms")
            try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder + "/B.nms")
            #expect(try String(contentsOfFile: folder + "/A.nms", encoding: .utf8) == "type A {}\n")
            #expect(try files.destinationOfSymbolicLink(atPath: folder + "/B.nms") == folder + "/A.nms")
            let permissions = try files.attributesOfItem(atPath: folder + "/A.nms")[.posixPermissions] as? Int
            #expect(permissions == 0o640)
        }
    }

    @Test func aReaderThatOpenedTheFileBeforeTheWriteReadsTheOldTextWhole() throws {
        try Self.withFolder { folder in
            let path = folder + "/A.nms"
            let reader = try #require(FileHandle(forReadingAtPath: path))
            defer { try? reader.close() }
            try LocalFileSystem().write(Array("type A {}\n".utf8), to: path)
            #expect(try reader.readToEnd() == Data(Self.written.utf8))
            #expect(try String(contentsOfFile: path, encoding: .utf8) == "type A {}\n")
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["A.nms"])
        }
    }

    @Test func aFileAnotherHardLinkNamesIsRefusedAndLeftAsItIs() throws {
        // Replacing the file would leave the other link with the old text.
        try Self.withFolder { folder in
            try FileManager.default.linkItem(atPath: folder + "/A.nms", toPath: folder + "/B.nms")
            #expect(throws: WriteRefusal(reason: "another hard link names it, and that link would keep the old text")) {
                try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder + "/A.nms")
            }
            #expect(try String(contentsOfFile: folder + "/A.nms", encoding: .utf8) == Self.written)
            #expect(try String(contentsOfFile: folder + "/B.nms", encoding: .utf8) == Self.written)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == ["A.nms", "B.nms"])
        }
    }

    @Test func aWriteKeepsTheFilesExtendedAttributes() throws {
        try Self.withFolder { folder in
            let path = folder + "/A.nms"
            let mark = Array("kept".utf8)
            #expect(setxattr(path, "com.example.mark", mark, mark.count, 0, 0) == 0)
            try LocalFileSystem().write(Array("type A {}\n".utf8), to: path)
            var read = [UInt8](repeating: 0, count: 16)
            let count = getxattr(path, "com.example.mark", &read, read.count, 0, 0)
            #expect(count == mark.count)
            #expect(Array(read.prefix(max(count, 0))) == mark)
        }
    }

    @Test func aWriteItsFolderRefusesLeavesTheFileAsItWasAndNoOtherFile() throws {
        try Self.withFolder { folder in
            let files = FileManager.default
            try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
            defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
            #expect(throws: WriteRefusal(reason: "making a file beside it failed: Permission denied")) {
                try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder + "/A.nms")
            }
            #expect(try String(contentsOfFile: folder + "/A.nms", encoding: .utf8) == Self.written)
            #expect(try files.contentsOfDirectory(atPath: folder) == ["A.nms"])
        }
    }

    @Test func aWriteToAPathThatNamesNoFileFails() throws {
        try Self.withFolder { folder in
            #expect(throws: WriteRefusal(reason: "it names no file")) {
                try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder + "/Missing.nms")
            }
            #expect(throws: WriteRefusal(reason: "it names no file")) {
                try LocalFileSystem().write(Array("type A {}\n".utf8), to: folder)
            }
            #expect(!FileManager.default.fileExists(atPath: folder + "/Missing.nms"))
        }
    }

    @Test func theCommandSaysWhyItCantWriteAFile() throws {
        try Self.withFolder { folder in
            try FileManager.default.linkItem(atPath: folder + "/A.nms", toPath: folder + "/B.txt")
            let path = folder + "/A.nms"
            let result = FormatCommand(fileSystem: LocalFileSystem()).run(paths: [path], check: false, json: false)
            #expect(result == CommandResult(
                output: "", errorOutput: "namus: can't write \(path): another hard link names it, and that link "
                    + "would keep the old text\n",
                status: 2))
            #expect(try String(contentsOfFile: path, encoding: .utf8) == Self.written)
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
