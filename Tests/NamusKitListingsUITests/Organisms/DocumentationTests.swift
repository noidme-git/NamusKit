import Foundation
import Testing

/// The kit's DocC catalogue lists every public type the kit declares once in its landing page's topics, and every
/// article of the catalogue there too, so neither a type nor a recipe is left for a reader to stumble on. It reads
/// every level's sources, so it sits with the highest level that has code.
struct DocumentationTests {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitListingsUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The kit's sources.
    static let sources = root.appending(path: "Sources/NamusKitListingsUI")

    /// The catalogue's folder.
    static let catalogue = sources.appending(path: "NamusKitListingsUI.docc")

    /// The landing page's topics: what follows its "## Topics" heading.
    static func topics() throws -> String {
        let page = try String(contentsOf: catalogue.appending(path: "NamusKitListingsUI.md"), encoding: .utf8)
        return try #require(page.components(separatedBy: "## Topics").dropFirst().last)
    }

    /// The names of the public types declared at the top level of the kit's Swift files.
    static func declaredTypes() throws -> Set<String> {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        var names: Set<String> = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: sources.path(percentEncoded: false))
        where path.hasSuffix(".swift") {
            let text = try String(contentsOf: sources.appending(path: path), encoding: .utf8)
            names.formUnion(text.matches(of: declaration).map { String($0.output.1) })
        }
        return names
    }

    @Test("Every public type the kit declares is listed once in the topics, and every one listed exists")
    func typesAreListed() throws {
        let entry = /^- ``(\w+)``$/.anchorsMatchLineEndings()
        let listed = try Self.topics().matches(of: entry).map { String($0.output.1) }
        #expect(listed.count == Set(listed).count)
        #expect(Set(listed) == (try Self.declaredTypes()))
    }

    @Test("Every article in the catalogue is linked from the topics")
    func articlesAreLinked() throws {
        let entry = /^- <doc:(\w+)>$/.anchorsMatchLineEndings()
        let linked = Set(try Self.topics().matches(of: entry).map { String($0.output.1) })
        let articles = try FileManager.default.contentsOfDirectory(atPath: Self.catalogue.path(percentEncoded: false))
            .filter { $0.hasSuffix(".md") && $0 != "NamusKitListingsUI.md" }
            .map { String($0.dropLast(3)) }
        #expect(linked == Set(articles))
        #expect(linked.contains("ChatsAboutListings"))
    }
}
