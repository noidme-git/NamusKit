import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation

/// A Namus app a host draws, and the one owner of the state its runs keep: loading, ready, or failed with a way to
/// try again.
///
/// Give it an app you validated yourself, or let an ``AppHostModule`` load one as the app starts. Either way, draw it
/// with ``AppHost``, and add its step to the app's data wipe with ``register(into:)``, so a wipe erases the app state
/// its runs keep:
///
/// ```swift
/// let hosted = HostedApp(app: app, configuration: RendererConfiguration(keptState: preferences))
/// hosted.register(into: &registry)
/// // In the scene:
/// AppHost(hosted)
/// ```
///
/// The state is kept under one key, known as soon as the hosted app is made: the configuration's
/// ``RendererConfiguration/keptStateKey``, or else one from the module's identifier and folder, or the app's
/// identifier. Erase it through the wipe step, never by removing the key from the store yourself: the step also ends
/// every run still drawn and starts the app over, so nothing from before the wipe can keep it again.
///
/// It writes under "renderer.host": at notice the app it's ready to run, at info each new load and each wipe, at
/// debug a load not tried again and a wipe with nothing kept to erase, and at error a load that failed.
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
    public private(set) var phase: Phase
    /// What the renderer needs from the app, with the key its state is kept under filled in.
    @ObservationIgnored public private(set) var configuration: RendererConfiguration

    /// What opens links that lead inside the app, such as a ``RouteLinkOpener`` over NamusKitApp's `AppModel`, which
    /// usually exists only after its modules are made: set it before the app first runs. A run already going keeps
    /// the opener it started with.
    public var inAppLinks: (any InAppLinkOpener)? {
        get { configuration.inAppLinks }
        set { configuration.inAppLinks = newValue }
    }

    /// Where the runs keep the app state declared `persist`; nil when the configuration keeps nothing.
    nonisolated let keptState: PersistedState?
    /// The name of the data wipe step that erases the kept state: unique to the key it's kept under.
    nonisolated let wipeStepID: String

    @ObservationIgnored private var loader: (@Sendable () async throws(LanguageError) -> ValidatedApp)?
    @ObservationIgnored private var attempts: Int
    /// The runs made for the hosts drawing the app, held weakly: a host lets its run go when it goes.
    @ObservationIgnored private var runs: [WeakRuntime] = []
    @ObservationIgnored private let log: Log

    /// A hosted app running `app`, which you validated, configured by `configuration`.
    ///
    /// Its state is kept under the configuration's ``RendererConfiguration/keptStateKey``, or under a key made from
    /// the app's identifier.
    public convenience init(app: ValidatedApp, configuration: RendererConfiguration) {
        self.init(
            configuration: configuration,
            defaultKeptStateKey: PersistedState.key(forApp: app.manifest.id),
            phase: .ready(app, attempt: 1)
        )
        log.notice("Ready to run the app \(public: app.manifest.id): \(app.screens.count) screen(s)")
    }

    /// A hosted app that waits for a module to load it, keeping its state under the configuration's key, or else
    /// under `defaultKeptStateKey`.
    convenience init(configuration: RendererConfiguration, defaultKeptStateKey: String) {
        self.init(configuration: configuration, defaultKeptStateKey: defaultKeptStateKey, phase: .loading)
    }

    private init(configuration: RendererConfiguration, defaultKeptStateKey: String, phase: Phase) {
        var configuration = configuration
        let key = configuration.keptStateKey ?? defaultKeptStateKey
        configuration.keptStateKey = key
        self.configuration = configuration
        keptState = configuration.keptState.map {
            PersistedState(key: key, store: $0, maximumBytes: configuration.limits.keptStateBytes)
        }
        wipeStepID = "renderer:\(key)"
        self.phase = phase
        if case .ready = phase { attempts = 1 } else { attempts = 0 }
        var log = configuration.log
        log.category = "renderer.host"
        self.log = log
    }

    /// Adds the step that erases the app state the runs keep to an app's data wipe.
    ///
    /// The step's ID is "renderer:" followed by the key the state is kept under, so two hosted apps keeping state
    /// under different keys add two steps. It erases the state whether or not the app has loaded, and starts the app
    /// over, as a relaunch would: every run still drawn ends, its kept values back at their initial ones so nothing it
    /// was waiting to save can be saved, its screens' state and loaded data let go, and its running action lists
    /// cancelled, so nothing from before the wipe can write again; the hosts then draw a fresh run of the app. The
    /// app's signed remote settings aren't personal data, and stay.
    ///
    /// ```swift
    /// var registry = Registry()
    /// hosted.register(into: &registry)
    /// let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
    /// ```
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step(wipeStepID) { await self.eraseKeptState() })
    }

    /// Loads the app with `loader`, which ``retry()`` calls again.
    func load(with loader: @escaping @Sendable () async throws(LanguageError) -> ValidatedApp) async {
        self.loader = loader
        await load()
    }

    /// Loads the app again, after it failed.
    ///
    /// The hosted app is loading again before this returns, so a second tap on Try Again while the first load runs
    /// does nothing, and never starts a second load that would start the run over.
    ///
    /// - Returns: The task loading it, to await where that matters; nil, doing nothing, unless loading failed.
    @discardableResult
    public func retry() -> Task<Void, Never>? {
        guard case .failed = phase, loader != nil else {
            log.debug("Didn't load the app again: it hasn't failed")
            return nil
        }
        log.info("Loading the app again")
        phase = .loading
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

    /// A run of `app` for a host to draw, keeping its state where the hosted app does, which a data wipe reaches
    /// while it lasts.
    package func runtime(for app: ValidatedApp) -> AppRuntime {
        let runtime = AppRuntime(app: app, configuration: configuration, keptState: keptState)
        runs.removeAll { $0.runtime == nil }
        runs.append(WeakRuntime(runtime: runtime))
        return runtime
    }

    /// Erases the app state the runs keep, for a data wipe, and starts the app over. Each run still drawn first puts
    /// its kept values back to their initial ones without saving, then ends, so nothing it held or started can keep
    /// what the wipe erased; a ready app then gets a fresh run.
    func eraseKeptState() {
        let running = runs.compactMap(\.runtime)
        for runtime in running {
            runtime.appState.forgetKept()
            runtime.end()
        }
        runs.removeAll()
        if case .ready(let app, _) = phase {
            attempts += 1
            phase = .ready(app, attempt: attempts)
        }
        guard let keptState else {
            log.debug("Nothing to erase: no app state is kept; started the app over in \(running.count) host(s)")
            return
        }
        keptState.remove()
        log.info("Erased the kept app state, and started the app over in \(running.count) host(s)")
    }
}

/// A run a host draws, held without keeping it.
@MainActor
private struct WeakRuntime {
    weak var runtime: AppRuntime?
}
