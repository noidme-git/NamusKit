import Foundation
import Testing

/// The kit's DocC catalogue lists every public type once in its landing page's topics, and every article of the
/// catalogue there too, so neither a type nor a recipe is left for a reader to stumble on. It reads every level's
/// sources, so it sits with the highest level that has code.
struct DocumentationTests {
    /// The catalogue's folder.
    static let catalogue = PublicTypes.root.appending(path: "Sources/NamusKitChatUI/NamusKitChatUI.docc")

    /// The landing page's topics: what follows its "## Topics" heading.
    static func topics() throws -> String {
        let page = try String(contentsOf: catalogue.appending(path: "NamusKitChatUI.md"), encoding: .utf8)
        return try #require(page.components(separatedBy: "## Topics").dropFirst().last)
    }

    @Test("Every public type is listed once in the topics, and every type listed exists")
    func typesAreListed() throws {
        let entry = /^- ``(\w+)``$/.anchorsMatchLineEndings()
        let listed = try Self.topics().matches(of: entry).map { String($0.output.1) }
        #expect(listed.count == Set(listed).count)
        #expect(Set(listed) == (try PublicTypes.declared(inKit: "NamusKitChatUI")))
    }

    @Test("Every article in the catalogue is linked from the topics")
    func articlesAreLinked() throws {
        let entry = /^- <doc:(\w+)>$/.anchorsMatchLineEndings()
        let linked = Set(try Self.topics().matches(of: entry).map { String($0.output.1) })
        let articles = try FileManager.default.contentsOfDirectory(atPath: Self.catalogue.path(percentEncoded: false))
            .filter { $0.hasSuffix(".md") && $0 != "NamusKitChatUI.md" }
            .map { String($0.dropLast(3)) }
        #expect(linked == Set(articles))
    }
}
