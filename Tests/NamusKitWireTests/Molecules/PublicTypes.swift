import Foundation

/// The public types a kit declares at the top level of its sources, read from the files, so a new type can't go
/// unaccounted for. Nested types belong to the type they're declared in.
enum PublicTypes {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Molecules
        .deletingLastPathComponent() // NamusKitWireTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of `kit`'s Swift files.
    static func declared(inKit kit: String) throws -> Set<String> {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        var names: Set<String> = []
        for (_, text) in try sources(ofKit: kit) {
            for match in text.matches(of: declaration) {
                names.insert(String(match.output.1))
            }
        }
        return names
    }

    /// The text of each of `kit`'s Swift files, by its path inside the kit's folder.
    static func sources(ofKit kit: String) throws -> [String: String] {
        let folder = root.appending(path: "Sources").appending(path: kit)
        var texts: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
        where path.hasSuffix(".swift") {
            texts[path] = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
        }
        return texts
    }
}
