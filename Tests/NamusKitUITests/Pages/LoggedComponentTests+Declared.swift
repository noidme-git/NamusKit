import Foundation

extension LoggedComponent {
    /// Every category the kit's sources declare with `static let category = "…"`, read from the files.
    static func declaredCategories() throws -> Set<String> {
        let sources = URL(filePath: #filePath)
            .deletingLastPathComponent() // Pages
            .deletingLastPathComponent() // NamusKitUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitUI")
        var categories = Set<String>()
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in text.matches(of: #/static let category = "([^"]*)"/#) {
                categories.insert(String(match.output.1))
            }
        }
        return categories
    }
}
