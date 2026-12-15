import Foundation
import NamusKitLanguage

/// A bundle written to a temporary folder of its own, whose project folder holds a project's files, as an app's bundle
/// holds them, for the tests in this package. Remove it once the test is done with it.
package struct TestBundle {
    /// Why a bundle couldn't be made.
    package enum Failure: Error {
        /// The folder it was written to isn't a bundle.
        case notABundle
    }

    /// The bundle.
    package let bundle: Bundle
    /// The folder it was written to.
    private let root: URL

    /// A bundle whose project folder holds `contents`, by path in the folder. Nothing is left behind when it can't be
    /// written.
    package init(_ contents: [String: Data]) throws {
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
            guard let bundle = Bundle(url: root) else { throw Failure.notABundle }
            self.bundle = bundle
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
        self.root = root
    }

    /// The app `contents` hold, loaded as an app loads its own, through `AppLoader` from a bundle written for it and
    /// removed once it's loaded: checked against the lock among `contents`, then validated against `vocabulary` as a
    /// debug build. `clock` only times the loading, for the loader's log.
    package static func load(
        _ contents: [String: Data],
        vocabulary: Vocabulary,
        clock: some Clock<Duration> = ContinuousClock()
    ) async throws -> ValidatedApp {
        let written = try TestBundle(contents)
        defer { written.remove() }
        let loader = AppLoader(vocabulary: vocabulary, configuration: .debug, clock: clock)
        return try await loader.load(from: written.bundle)
    }

    /// Removes the bundle's folder.
    package func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
