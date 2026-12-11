import Foundation
import NamusKitCore

/// Loads an app's definitions at launch: from its own signed bundle, checked against the lock, read strictly and
/// validated whole against what kits and the app registered.
///
/// It's the only way to get a ``ValidatedApp``, and it takes only a `Bundle`: there's no way to load definitions from
/// bytes, a file path or the network, so everything an app can show is in the build that was reviewed. The checks a
/// build ran are run again here, so a renderer never trusts a file because a tool once passed it.
///
/// ```swift
/// let loader = AppLoader(vocabulary: vocabulary, log: log)
/// let app = try await loader.load(from: .main)
/// ```
public struct AppLoader: Sendable {
    /// The folder in the bundle that holds the project, unless the app names another.
    public static let defaultFolder = FileFormat.defaultFolder

    private let vocabulary: Vocabulary
    private let limits: Limits
    private let configuration: BuildConfiguration
    /// The configuration asked for, which a release build doesn't relax to.
    private let requestedConfiguration: BuildConfiguration
    private let stopwatch: Stopwatch
    private let log: Log

    /// A loader checking projects against `vocabulary`.
    ///
    /// - Parameters:
    ///   - vocabulary: What kits and the app registered.
    ///   - limits: The bounds every file is held to.
    ///   - configuration: The build's configuration. A screen nothing reaches is an error in a release build and a
    ///     warning in a debug one, so work in progress still runs. Only a debug build of this kit may check as debug:
    ///     a release build of this kit checks as release whatever's asked.
    ///   - clock: The clock loading is timed on. Tests pass one they move by hand.
    ///   - log: Where loading is noted, under "language.loader" and its parts: counts, codes and the time taken, never
    ///     a file's content.
    public init(
        vocabulary: Vocabulary,
        limits: Limits = .standard,
        configuration: BuildConfiguration = .release,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.init(
            vocabulary: vocabulary, limits: limits, configuration: configuration, compiledAs: .compiled, clock: clock,
            log: log
        )
    }

    /// A loader as a build of this kit compiled as `built` makes it: the seam tests take to check a release build.
    init(
        vocabulary: Vocabulary,
        limits: Limits = .standard,
        configuration: BuildConfiguration,
        compiledAs built: BuildConfiguration,
        clock: some Clock<Duration>,
        log: Log = .disabled
    ) {
        self.vocabulary = vocabulary
        self.limits = limits
        self.configuration = configuration.checked(in: built)
        requestedConfiguration = configuration
        stopwatch = Stopwatch(clock)
        self.log = log
    }

    /// The app the bundle holds in `folder`.
    ///
    /// Reads every file of the folder, refuses the project unless the lock lists each file with its exact digest,
    /// then reads and validates the whole app. Runs off the caller's actor: reading and hashing touch the disk.
    ///
    /// - Parameters:
    ///   - bundle: The app's bundle, usually `.main`.
    ///   - folder: The folder in the bundle that holds the project: one name of letters, digits and hyphens.
    /// - Throws: ``LanguageError/invalid(_:)`` with every problem found.
    @concurrent
    public func load(from bundle: Bundle, folder: String = defaultFolder) async throws(LanguageError) -> ValidatedApp {
        var log = log
        log.category = "language.loader"
        if configuration != requestedConfiguration {
            log.notice("Checking as a release build: a release build ignores the debug configuration")
        }
        let start = stopwatch.elapsed
        do {
            let app = try loadProject(from: bundle, folder: folder)
            let elapsed = stopwatch.elapsed - start
            log.notice("Loaded an app of \(app.screens.count) screen(s) and \(app.nodeCount) node(s) in \(elapsed)")
            return app
        } catch {
            log.error("Couldn't load the app: \(error)")
            throw error
        }
    }

    private func loadProject(from bundle: Bundle, folder: String) throws(LanguageError) -> ValidatedApp {
        guard Self.isFolderName(folder), let url = bundle.url(forResource: folder, withExtension: nil) else {
            throw .invalid([
                Diagnostic(
                    .missingManifest,
                    file: "",
                    at: .root,
                    "The bundle has no project folder by that name. Add the folder to the app's resources."
                )
            ])
        }
        let files = try ProjectFolder(url: url, limits: limits, log: log).read()
        let reader = DefinitionReader(limits: limits, log: log)
        let problems = Lockfile(log: log).verify(files, reader: reader)
        guard problems.isEmpty else { throw .invalid(problems) }
        return try Validator(vocabulary: vocabulary, limits: limits, configuration: configuration, log: log).validate(
            files
        )
    }

    /// Whether `name` is one plain folder name, so a caller can't reach outside the bundle's resources.
    static func isFolderName(_ name: String) -> Bool {
        (1...64).contains(name.utf8.count)
            && name.utf8.allSatisfy { ASCII.isLetterOrDigit($0) || $0 == UInt8(ascii: "-") }
    }
}
