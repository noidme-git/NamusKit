import Foundation
@testable import NamusSyntax

/// The source files of the 1.0 draft's folder: every `.nms` file of the vectors (spec 12.1) and of the examples,
/// each with its path from that folder and its bytes, in the order of their paths.
enum SourceCorpus {
    /// Every source file.
    static let files: [(path: String, bytes: [UInt8])] = {
        let folders = ["vectors", "examples"].map { Specification.folder.appending(path: $0) }
        var files: [(path: String, bytes: [UInt8])] = []
        for folder in folders {
            let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            while let url = walk?.nextObject() as? URL {
                guard url.pathExtension == "nms", let data = try? Data(contentsOf: url) else { continue }
                files.append((String(url.path.dropFirst(Specification.folder.path.count + 1)), Array(data)))
            }
        }
        return files.sorted { $0.path < $1.path }
    }()

    /// The source files that read with no error.
    static let validFiles: [(path: String, bytes: [UInt8])] = files.filter {
        Parser.parse(SourceFile(path: "Any.nms", bytes: $0.bytes)).errors.isEmpty
    }
}
