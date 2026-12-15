import Foundation
import NamusKitRenderer

/// The language's example apps in docs/namus/examples, read as files, for the tests in this package.
package enum ExampleProjects {
    /// Why an example couldn't be read.
    package enum Failure: Error {
        /// The example has no String Catalog, or it isn't one.
        case unreadableCatalog
    }

    /// The package's root, four folders up from this file.
    package static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Molecules
        .deletingLastPathComponent() // NamusKitRendererTesting
        .deletingLastPathComponent() // Sources
        .deletingLastPathComponent()

    /// The examples' names.
    package static let names = ["shop", "chat"]

    /// The folder of the example `name`.
    package static func folder(_ name: String) -> URL {
        root.appending(path: "docs/namus/examples").appending(path: name)
    }

    /// The files of the example `name`, by path in its folder.
    package static func contents(_ name: String) throws -> [String: Data] {
        let folder = folder(name)
        var contents: [String: Data] = [:]
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = enumerator?.nextObject() as? URL {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count + 1))
            contents[path] = try Data(contentsOf: url)
        }
        return contents
    }

    /// The example's words, read from its String Catalog, in every locale it translates into.
    ///
    /// An in-memory table holds one format a key, with no plural rules, so a key that varies (by plural, by device)
    /// is read in its `other` form, the one every variation has.
    package static func strings(_ contents: [String: Data]) throws -> InMemoryStringTable {
        guard let catalog = contents["Namus.xcstrings"],
              let object = try JSONSerialization.jsonObject(with: catalog) as? [String: Any] else {
            throw Failure.unreadableCatalog
        }
        let strings = object["strings"] as? [String: Any] ?? [:]
        var formats: [String: [String: String]] = [:]
        for (key, entry) in strings {
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
            for (locale, localization) in localizations {
                if let value = format(of: localization) { formats[locale, default: [:]][key] = value }
            }
        }
        return InMemoryStringTable(formats)
    }

    /// The format a localization (or one of its variations) holds: its string unit, or its variations' `other` form.
    private static func format(of localization: Any) -> String? {
        guard let members = localization as? [String: Any] else { return nil }
        if let unit = members["stringUnit"] as? [String: Any], let value = unit["value"] as? String { return value }
        let variations = members["variations"] as? [String: Any] ?? [:]
        for kind in variations.keys.sorted() {
            if let other = (variations[kind] as? [String: Any])?["other"], let value = format(of: other) {
                return value
            }
        }
        return nil
    }
}
