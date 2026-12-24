import Foundation

/// The package's kits that hold a String Catalog of their own, read by path: the one reader of catalogues in this
/// target, which the kit's catalogue tests and the comment, spelling and placeholder checks share, so the checks of
/// every kit read the same kits.
enum KitCatalogs {
    /// The package's sources, `Sources`, three folders up from this file.
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent() // Atoms
        .deletingLastPathComponent() // NamusKitUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()
        .appending(path: "Sources")

    /// The kits with a catalogue, by their folder under Sources, in order.
    static let kits: [String] = {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: sources.path())) ?? []
        return folders.filter { FileManager.default.fileExists(atPath: catalogURL(of: $0).path()) }.sorted()
    }()

    /// The folder of `kit`, such as Sources/NamusKitPlacesUI.
    static func folder(of kit: String) -> URL {
        sources.appending(path: kit)
    }

    /// The catalogue of `kit`, decoded.
    static func catalog(of kit: String) throws -> StringCatalog {
        try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: catalogURL(of: kit)))
    }

    /// Where the catalogue of `kit` is.
    private static func catalogURL(of kit: String) -> URL {
        folder(of: kit).appending(path: "Resources/Localizable.xcstrings")
    }
}
