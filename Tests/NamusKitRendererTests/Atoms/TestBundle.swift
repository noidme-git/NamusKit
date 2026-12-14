import Foundation
import NamusKitLanguage
import Testing

/// A bundle written to a temporary folder of its own, whose project folder holds a project's files, as an app's bundle
/// holds them. Remove it once the test is done with it.
struct TestBundle {
    /// The bundle.
    let bundle: Bundle
    /// The folder it was written to.
    private let root: URL

    /// A bundle whose project folder holds `contents`, by path in the folder. Nothing is left behind when it can't be
    /// written.
    init(_ contents: [String: Data]) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "renderer-tests-\(UUID().uuidString)")
        do {
            let folder = root.appending(path: AppLoader.defaultFolder)
            for (path, data) in contents {
                let url = folder.appending(path: path)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: url)
            }
            bundle = try #require(Bundle(url: root))
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
        self.root = root
    }

    /// Removes the bundle's folder.
    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
