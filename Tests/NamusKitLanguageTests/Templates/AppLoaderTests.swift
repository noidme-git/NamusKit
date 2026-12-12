import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitLanguage

/// Loading at launch: only from a bundle, only with the lock, only when valid.
@Suite struct AppLoaderTests {
    let loader = AppLoader(vocabulary: TestVocabulary.standard, clock: ManualClock())

    @Test func aLockedValidProjectLoads() async throws {
        try await TemporaryBundle.with(TestProject.minimal.lockedFiles) { bundle in
            let app = try await loader.load(from: bundle)
            #expect(app.screens.keys.sorted() == ["home"])
            #expect(app.manifest.id == "test")
        }
    }

    @Test(arguments: ExampleProjects.names)
    func theExamplesLoad(name: String) async throws {
        try await TemporaryBundle.with(ExampleProjects.files(name)) { bundle in
            let app = try await loader.load(from: bundle)
            #expect(app.warnings.isEmpty, "\(app.warnings)")
        }
    }

    @Test func aProjectWithoutItsLockDoesntLoad() async throws {
        let error = await TemporaryBundle.refusal(TestProject.minimal.projectFiles, loader: loader)
        #expect(error?.diagnostics.map(\.code) == [.lockMissing])
    }

    @Test func aChangedFileDoesntLoad() async throws {
        var files = TestProject.minimal.lockedFiles
        files.contents["screens/home.namus.json"] = Data(
            TestProject.screen("home", body: #"{ "type": "Spacer" }"#).utf8
        )
        let error = await TemporaryBundle.refusal(files, loader: loader)
        #expect(error?.diagnostics.map(\.code) == [.hashMismatch])
    }

    @Test func anInvalidProjectDoesntLoadEvenWithALock() async throws {
        let files = TestProject.minimal.home(body: #"{ "type": "Carousel" }"#).lockedFiles
        let error = await TemporaryBundle.refusal(files, loader: loader)
        #expect(error?.diagnostics.map(\.code) == [.unknownComponent])
    }

    @Test(arguments: ["", "../Namus", "Namus/screens", ".hidden", "Missing"])
    func theFolderIsOnePlainNameInTheBundle(folder: String) async throws {
        try await TemporaryBundle.with(TestProject.minimal.lockedFiles) { bundle in
            let error = await #expect(throws: LanguageError.self) {
                try await loader.load(from: bundle, folder: folder)
            }
            #expect(error?.diagnostics.map(\.code) == [.missingManifest])
        }
    }

    @Test func aDebugBuildLoadsAScreenNothingReachesWithAWarning() async throws {
        let files = TestProject.minimal
            .with("screens/draft.namus.json", TestProject.screen("draft", body: #"{ "type": "Spacer" }"#))
            .lockedFiles
        let debug = AppLoader(vocabulary: TestVocabulary.standard, configuration: .debug, clock: ManualClock())
        try await TemporaryBundle.with(files) { bundle in
            let app = try await debug.load(from: bundle)
            #expect(app.warnings.map(\.code) == [.unreachableScreen])
        }
        let error = await TemporaryBundle.refusal(files, loader: loader)
        #expect(error?.diagnostics.map(\.code) == [.unreachableScreen])
    }

    /// A debug build checks as it's asked; a release build checks as release whatever it's asked.
    @Test(arguments: zip(
        [
            (BuildConfiguration.debug, BuildConfiguration.debug), (.release, .debug), (.debug, .release),
            (.release, .release)
        ],
        [BuildConfiguration.debug, .release, .release, .release]
    ))
    func onlyADebugBuildChecksAsDebug(
        askedAndBuilt: (BuildConfiguration, BuildConfiguration),
        expected: BuildConfiguration
    ) {
        let (asked, built) = askedAndBuilt
        #expect(asked.checked(in: built) == expected)
    }

    @Test func aReleaseBuildOfTheKitRefusesAScreenNothingReachesWhateverItsAsked() async throws {
        let files = TestProject.minimal
            .with("screens/draft.namus.json", TestProject.screen("draft", body: #"{ "type": "Spacer" }"#))
            .lockedFiles
        let release = AppLoader(
            vocabulary: TestVocabulary.standard, configuration: .debug, compiledAs: .release, clock: ManualClock()
        )
        let error = await TemporaryBundle.refusal(files, loader: release)
        #expect(error?.diagnostics.map(\.code) == [.unreachableScreen])
        #expect(error?.diagnostics.first?.severity == .error)
    }

    @Test func aLinkInTheProjectIsRefusedNotFollowed() async throws {
        try await TemporaryBundle.with(TestProject.minimal.lockedFiles) { bundle in
            let folder = try #require(bundle.url(forResource: AppLoader.defaultFolder, withExtension: nil))
            try FileManager.default.createSymbolicLink(
                at: folder.appending(path: "screens/linked.namus.json"),
                withDestinationURL: folder.appending(path: "screens/home.namus.json")
            )
            let error = await #expect(throws: LanguageError.self) { try await loader.load(from: bundle) }
            #expect(error?.diagnostics.map(\.code) == [.unexpectedFile])
        }
    }

    @Test func aLinkOutOfTheProjectIsRefusedNotFollowed() async throws {
        try await TemporaryBundle.with(TestProject.minimal.lockedFiles) { bundle in
            let folder = try #require(bundle.url(forResource: AppLoader.defaultFolder, withExtension: nil))
            let outside = folder.deletingLastPathComponent().appending(path: "outside.namus.json")
            try Data(TestProject.screen("outside", body: #"{ "type": "Spacer" }"#).utf8).write(to: outside)
            try FileManager.default.createSymbolicLink(
                at: folder.appending(path: "screens/outside.namus.json"),
                withDestinationURL: outside
            )
            let error = await #expect(throws: LanguageError.self) { try await loader.load(from: bundle) }
            #expect(error?.diagnostics.map(\.code) == [.unexpectedFile])
        }
    }
}

/// A bundle in a temporary folder, holding a project in its resource folder, removed when the test ends.
enum TemporaryBundle {
    /// Runs `body` with a bundle whose `Namus` folder holds `files`.
    @discardableResult
    static func with<Result>(_ files: ProjectFiles, _ body: (Bundle) async throws -> Result) async throws -> Result {
        let root = FileManager.default.temporaryDirectory.appending(path: "language-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try write(files, to: root.appending(path: AppLoader.defaultFolder))
        let bundle = try #require(Bundle(url: root))
        return try await body(bundle)
    }

    /// Runs `body` with a folder holding `files`.
    @discardableResult
    static func withFolder<Result>(_ files: ProjectFiles, _ body: (URL) throws -> Result) throws -> Result {
        let root = FileManager.default.temporaryDirectory.appending(path: "language-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try write(files, to: root)
        return try body(root)
    }

    /// The error loading `files` throws, or nil when they load.
    static func refusal(_ files: ProjectFiles, loader: AppLoader) async -> LanguageError? {
        do {
            return try await with(files) { bundle -> LanguageError? in
                do {
                    _ = try await loader.load(from: bundle)
                    return nil
                } catch let error as LanguageError {
                    return error
                }
            }
        } catch {
            Issue.record("Couldn't write the bundle: \(error)")
            return nil
        }
    }

    /// Loads `files` with a loader writing to `log`, expecting a refusal.
    static func expectRefusal(_ files: ProjectFiles, log: Log) async {
        let loader = AppLoader(vocabulary: TestVocabulary.standard, clock: ManualClock(), log: log)
        let error = await refusal(files, loader: loader)
        #expect(error != nil)
    }

    private static func write(_ files: ProjectFiles, to folder: URL) throws {
        for (path, data) in files.contents {
            let url = folder.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url)
        }
    }
}
