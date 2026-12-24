import Foundation

/// The public types a kit declares at the top level of its sources, read from the files, so a new type can't go
/// unaccounted for, and the sources' text, so a list of what they log can't go stale. Nested types belong to the type
/// they're declared in.
enum PublicTypes {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitPlacesNostrTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of `kit`'s Swift files.
    static func declared(inKit kit: String) throws -> Set<String> {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        return try Set(sourceText(ofKit: kit).matches(of: declaration).map { String($0.output.1) })
    }

    /// The text of every Swift file in `kit`'s sources, one after another.
    static func sourceText(ofKit kit: String) throws -> String {
        let folder = root.appending(path: "Sources").appending(path: kit)
        var text = ""
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
        where path.hasSuffix(".swift") {
            text += try String(contentsOf: folder.appending(path: path), encoding: .utf8) + "\n"
        }
        return text
    }
}
