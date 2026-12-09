import Foundation

/// The kit's source files, read from the package, so a new public type or a file that starts logging can't go
/// unaccounted for. Nested types belong to the type they're declared in.
enum PublicTypes {
    /// The kit whose sources these are.
    static let kit = "NamusKitContactsUI"

    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitContactsUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of the kit's Swift files.
    static func declared() throws -> Set<String> {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        var names: Set<String> = []
        for file in try sourceFiles() {
            let text = try sourceText(ofFile: file)
            names.formUnion(text.matches(of: declaration).map { String($0.output.1) })
        }
        return names
    }

    /// The Swift files of the kit's sources, relative to its folder, in `level` or in every level when nil.
    static func sourceFiles(level: String? = nil) throws -> [String] {
        let folder = root.appending(path: "Sources").appending(path: kit)
        return try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { path in path.hasSuffix(".swift") && (level.map { path.hasPrefix("\($0)/") } ?? true) }
            .sorted()
    }

    /// The text of one of the kit's source files, by its path relative to the kit's folder, without its comments.
    static func sourceText(ofFile file: String) throws -> String {
        let url = root.appending(path: "Sources").appending(path: kit).appending(path: file)
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: "\n")
    }
}
