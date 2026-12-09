import Foundation
import Testing

/// The kit's DocC catalogue lists every public type once, under its level, so none goes undocumented and none is
/// curated in two places.
struct DocumentationTests {
    /// The kit's sources, four folders up from this file.
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent() // Pages
        .deletingLastPathComponent() // NamusKitUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()
        .appending(path: "Sources/NamusKitUI")

    /// The names of the public types declared at the top level of the kit's Swift files.
    static func publicTypes() throws -> [String] {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        return try files(withExtension: "swift").flatMap { text in
            text.matches(of: declaration).map { String($0.output.1) }
        }
    }

    /// The type names the catalogue's pages list in their topics, as "- ``Name``", once for each time they're listed.
    static func listedTypes() throws -> [String] {
        let entry = /^- ``(\w+)``$/.anchorsMatchLineEndings()
        return try files(withExtension: "md").flatMap { text in
            text.matches(of: entry).map { String($0.output.1) }
        }
    }

    /// The text of every file under the kit's sources with `pathExtension`.
    static func files(withExtension pathExtension: String) throws -> [String] {
        var texts: [String] = []
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == pathExtension else { continue }
            texts.append(try String(contentsOf: file, encoding: .utf8))
        }
        return texts
    }

    @Test("Every public type is listed in the catalogue's topics, and only once")
    func everyTypeOnce() throws {
        let listed = try Self.listedTypes()
        #expect(Set(try Self.publicTypes()) == Set(listed))
        let repeated = Dictionary(grouping: listed, by: { $0 }).filter { $0.value.count > 1 }.keys
        #expect(repeated.isEmpty, "\(repeated.sorted())")
    }
}
