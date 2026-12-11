import Foundation
import NamusKitApp
import NamusKitCore
import NamusKitLanguage
import Observation

/// Loads a Namus app from the app's bundle as the app starts, as one of its NamusKitApp modules.
///
/// It adds the renderer's components and the configuration's adapters to the registry every module shares, so the
/// language checks definitions against exactly what this renderer draws together with what other kits register. When
/// it starts, it validates the project with the vocabulary all modules registered into, and the host draws it:
///
/// ```swift
/// let renderer = AppHostModule(configuration: RendererConfiguration(data: messages, keptState: settingsStore))
/// let model = AppModel(modules: [messagesModule, renderer])
/// // Links that lead inside the app go through the model's route table, once the model exists:
/// renderer.app.inAppLinks = RouteLinkOpener(model)
/// // In the scene:
/// AppRoot(model: model) { AppHost(renderer.app) }
/// ```
///
/// A project that doesn't validate doesn't stop the app: the host shows that it couldn't start, with Try Again. The
/// module also adds a data wipe step that erases the app state it kept, under a key made from its own identifier and
/// folder, so a wipe erases it whether or not the project has loaded, and puts the kept values of the app while it
/// runs back to their initial ones, so a write after the wipe can't save them again.
public struct AppHostModule: Module {
    /// The module's identifier.
    public let id: ModuleID
    /// The app it loads, for ``AppHost/init(_:)``.
    public let app: HostedApp

    private let bundle: Bundle
    private let folder: String
    private let adapters: ComponentAdapters
    /// Makes the loader once the vocabulary is known, with the build, the limits and the clock given.
    private let makeLoader: @Sendable (Vocabulary, Log) -> AppLoader

    /// A module loading the project in `folder` of `bundle`.
    ///
    /// - Parameters:
    ///   - id: The module's identifier.
    ///   - bundle: The bundle holding the project, usually `.main`.
    ///   - folder: The project's folder in the bundle.
    ///   - build: The build's configuration, for the checks that differ between debug and release builds.
    ///   - limits: The bounds every file of the project is held to.
    ///   - configuration: What the renderer needs from the app.
    ///   - clock: The clock loading is timed on.
    @MainActor
    public init(
        id: ModuleID = "renderer",
        bundle: Bundle = .main,
        folder: String = AppLoader.defaultFolder,
        build: BuildConfiguration = .release,
        limits: Limits = .standard,
        configuration: RendererConfiguration,
        clock: some Clock<Duration> = ContinuousClock()
    ) {
        self.id = id
        self.bundle = bundle
        self.folder = folder
        adapters = configuration.adapters
        makeLoader = { vocabulary, log in
            AppLoader(vocabulary: vocabulary, limits: limits, configuration: build, clock: clock, log: log)
        }
        var configuration = configuration
        if configuration.keptStateKey == nil {
            configuration.keptStateKey = PersistedState.key(forModule: id.rawValue, folder: folder)
        }
        app = HostedApp(configuration: configuration)
    }

    /// Adds the renderer's components, the configuration's adapters and native screens, and the wipe of kept state,
    /// as a step named after the module, so an app with several renderer modules has one step for each.
    public func register(into registry: inout Registry) {
        adapters.register(into: &registry)
        let app = app
        registry.add(DataWipe.Step(Self.wipeStepID(forModule: id)) { await app.eraseKeptState() })
    }

    /// The name of the wipe step of the module `id`, unique among the app's renderer modules.
    static func wipeStepID(forModule id: ModuleID) -> String {
        "renderer.state:\(id.rawValue)"
    }

    /// Validates the project against everything the app's modules registered, and hands it to the host.
    public func start(with context: any ModuleContext) async throws {
        let loader = makeLoader(Vocabulary(registry: context.registry, log: context.log), context.log)
        let bundle = bundle
        let folder = folder
        await app.load(with: { () async throws(LanguageError) -> ValidatedApp in
            try await loader.load(from: bundle, folder: folder)
        })
    }
}

/// A Namus app an ``AppHostModule`` loads: loading, ready, or failed with a way to try again.
@MainActor
@Observable
public final class HostedApp {
    /// How far loading got.
    public enum Phase: Sendable {
        /// The project is being read and validated.
        case loading
        /// The app is ready to run; `attempt` counts the loads, so a reload starts a fresh run.
        case ready(ValidatedApp, attempt: Int)
        /// The project didn't validate, or couldn't be read.
        case failed
    }

    /// How far loading got.
    public private(set) var phase: Phase = .loading
    /// What the renderer needs from the app.
    @ObservationIgnored public private(set) var configuration: RendererConfiguration

    /// What opens links that lead inside the app, such as a ``RouteLinkOpener`` over NamusKitApp's `AppModel`, which
    /// usually exists only after its modules are made: set it before the app first loads. A run already going keeps
    /// the opener it started with.
    public var inAppLinks: (any InAppLinkOpener)? {
        get { configuration.inAppLinks }
        set { configuration.inAppLinks = newValue }
    }

    @ObservationIgnored private var loader: (@Sendable () async throws(LanguageError) -> ValidatedApp)?
    @ObservationIgnored private var attempts = 0
    /// The runs made for the hosts drawing the app, held weakly: a host lets its run go when it goes.
    @ObservationIgnored private var runs: [WeakRuntime] = []
    @ObservationIgnored private let log: Log

    init(configuration: RendererConfiguration) {
        self.configuration = configuration
        var log = configuration.log
        log.category = "renderer.host"
        self.log = log
    }

    /// Loads the app with `loader`, which ``retry()`` calls again.
    func load(with loader: @escaping @Sendable () async throws(LanguageError) -> ValidatedApp) async {
        self.loader = loader
        await load()
    }

    /// Loads the app again, after it failed.
    ///
    /// - Returns: The task loading it, to await where that matters; nil, doing nothing, unless loading failed.
    @discardableResult
    public func retry() -> Task<Void, Never>? {
        guard case .failed = phase else {
            log.debug("Didn't load the app again: it hasn't failed")
            return nil
        }
        log.info("Loading the app again")
        return Task { await load() }
    }

    private func load() async {
        guard let loader else { return }
        phase = .loading
        do {
            let app = try await loader()
            attempts += 1
            phase = .ready(app, attempt: attempts)
            log.notice("Loaded the app \(public: app.manifest.id): \(app.screens.count) screen(s)")
        } catch {
            phase = .failed
            log.error("The app couldn't start: \(error)")
        }
    }

    /// A run of `app` for a host to draw, which a data wipe reaches while it lasts.
    func runtime(for app: ValidatedApp) -> AppRuntime {
        let runtime = AppRuntime(app: app, configuration: configuration)
        runs.removeAll { $0.runtime == nil }
        runs.append(WeakRuntime(runtime: runtime))
        return runtime
    }

    /// Erases the app state the renderer kept, for a data wipe: under the configuration's key, known before the app
    /// loads, or the loaded app's own. Each run still drawn first puts its kept values back to their initial ones
    /// without saving, so its next write can't keep what the wipe erased.
    func eraseKeptState() {
        guard let store = configuration.keptState else {
            log.debug("Nothing to erase: no app state is kept")
            return
        }
        let key: String
        if let chosen = configuration.keptStateKey {
            key = chosen
        } else if case .ready(let app, _) = phase {
            key = PersistedState.key(forApp: app.manifest.id)
        } else {
            log.warning("Couldn't erase the kept app state: its key waits for the app to load")
            return
        }
        let running = runs.compactMap(\.runtime)
        for runtime in running {
            runtime.appState.forgetKept()
        }
        PersistedState(key: key, store: store).remove()
        log.info("Erased the kept app state, and reset it in \(running.count) running app(s)")
    }
}

/// A run a host draws, held without keeping it.
@MainActor
private struct WeakRuntime {
    weak var runtime: AppRuntime?
}
