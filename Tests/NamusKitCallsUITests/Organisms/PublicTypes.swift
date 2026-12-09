import Foundation

/// The public types a kit declares at the top level of its sources, read from the files, so a new type can't go
/// unaccounted for. Nested types belong to the type they're declared in.
enum PublicTypes {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitCallsUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of `kit`'s Swift files.
    static func declared(inKit kit: String) throws -> Set<String> {
        try matches(of: /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/, inKit: kit)
    }

    /// The names of the types `kit`'s Swift files extend at the top level, its own and other kits'.
    static func extended(inKit kit: String) throws -> Set<String> {
        try matches(of: /^extension (\w+(?:\.\w+)*)/, inKit: kit)
    }

    private static func matches(of pattern: Regex<(Substring, Substring)>, inKit kit: String) throws -> Set<String> {
        let folder = root.appending(path: "Sources").appending(path: kit)
        let declaration = pattern.anchorsMatchLineEndings()
        var names: Set<String> = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
        where path.hasSuffix(".swift") {
            let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
            for match in text.matches(of: declaration) {
                names.insert(String(match.output.1))
            }
        }
        return names
    }
}
