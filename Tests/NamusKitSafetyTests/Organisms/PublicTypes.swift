import Foundation

/// The public types a kit declares at the top level of its sources, read from the files, so a new type can't go
/// unaccounted for. Nested types belong to the type they're declared in.
enum PublicTypes {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitSafetyTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of `kit`'s Swift files.
    static func declared(inKit kit: String) throws -> Set<String> {
        Set(try sourceFiles(ofKit: kit).flatMap(\.declared))
    }

    /// The text of the Swift file in `kit`'s sources that declares the public type `name` at the top level, or nil
    /// when none does.
    static func sourceText(declaring name: String, inKit kit: String) throws -> String? {
        try sourceFiles(ofKit: kit).first { $0.declared.contains(name) }?.text
    }

    /// Each Swift file in `kit`'s sources: its text, and the public types it declares at the top level.
    private static func sourceFiles(ofKit kit: String) throws -> [(text: String, declared: [String])] {
        let folder = root.appending(path: "Sources").appending(path: kit)
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        return try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasSuffix(".swift") }
            .map { path in
                let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
                return (text: text, declared: text.matches(of: declaration).map { String($0.output.1) })
            }
    }
}
