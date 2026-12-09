import Testing

/// The kit's DocC catalogue names every public type in its topics, so none is left for a reader to stumble on. It
/// reads every level's sources, so it sits with the highest level that has code.
@Suite("The kit's documentation")
struct DocumentationTests {
    @Test("Every public type is listed in the catalogue's topics, and every type listed exists")
    func topics() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMediaUI")
        let page = try PublicTypes.catalogue(ofKit: "NamusKitMediaUI")
        let topics = try #require(page.components(separatedBy: "## Topics").last)
        let listed = Set(topics.matches(of: /- ``(\w+)``/).map { String($0.output.1) })
        #expect(listed == declared)
    }
}
