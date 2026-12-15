import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRealtime
import NamusKitUI
import Observation

/// A validated app while it runs: its state, its screens' sessions, where the person is, its theme, and the runner of
/// its actions.
///
/// The host view makes one for the app it's given and draws from it. Everything here reads the `ValidatedApp` as it
/// is: the renderer never parses a definition again, never checks again what the validator proved (the types of
/// formulas, the remote gate's verdicts, the run graph), and holds at run time only what a validator can't know
/// ahead: values, a person's taps and the device's state.
///
/// It runs while its host shows (``start()``) and pauses while it doesn't (``stop()``): its clock, its screens'
/// sources, its watch of the network and its fetch of remote settings stop, and their state stays; the kept app
/// state waiting to be saved is saved. Letting the runtime go ends everything it started: its clock, the lists a tab
/// started, and every list its screens started, a list still running as its screen leaves too.
///
/// It writes under "renderer": at debug its start and stop, its end for good, its clock, and each screen's session
/// made or let go, by the screen's identifier; at notice each theme chosen, and the device going online or offline; at
/// warning a theme refused or made with fallback colours, and, once as it's made, each time limit longer than the
/// limits' `timePerRun`, which no wait in a run reaches.
@MainActor
@Observable
package final class AppRuntime {
    /// The app.
    @ObservationIgnored package let app: ValidatedApp
    /// What the app gave the renderer.
    @ObservationIgnored let configuration: RendererConfiguration
    /// The records and enumerations values are checked against.
    @ObservationIgnored let types: TypeCatalog
    /// Rebuilds every value that comes into the app from outside its formulas, as content of the type the app declared
    /// for it: an endpoint's response, a data loader's values and a capability's result, so one set of rules holds
    /// them all.
    @ObservationIgnored let content: ContentDecoder
    /// The app's state.
    @ObservationIgnored let appState: StateStore
    /// The settings formulas read: the bundled defaults, with the accepted remote values in their place while they
    /// last.
    private(set) var settings: Value
    /// The bundled defaults, by setting key.
    @ObservationIgnored private let defaultSettings: [String: Value]
    /// The signed remote settings; nil when the app lets nothing change remotely or reaches no backend.
    @ObservationIgnored private(set) var remoteSettings: RemoteSettings?
    /// The read-only context formulas read under `env`.
    @ObservationIgnored package let environment: EnvironmentModel
    /// Where the person is.
    @ObservationIgnored let navigation: NavigationModel
    /// Computes formulas, held to the app's step budget.
    @ObservationIgnored let evaluator: FormulaEvaluator
    /// The formulas evaluated and the steps they took, counted while a test or a tool measures the work drawing takes;
    /// nil, and nothing counted, otherwise.
    @ObservationIgnored package var evaluationCount: EvaluationCount?
    /// Spaces out repeated log lines.
    @ObservationIgnored let throttle: LogThrottle
    /// The log, under "renderer".
    @ObservationIgnored let log: Log
    /// Runs the app's actions.
    @ObservationIgnored private(set) var runner: ActionRunner!

    /// The theme chosen with `theme.choose`, or the manifest's default.
    package private(set) var themeID: Identifier
    /// The theme the app wears now.
    private(set) var theme: Theme = .glass
    /// Hands a link that leads out of the app to the system; the host sets it from SwiftUI's `openURL`.
    @ObservationIgnored var openOutside: (@MainActor (URL) async -> Bool)?

    /// Each screen instance's session, observed, so a screen draws once its session is made and draws nothing once
    /// it's let go.
    private var sessions: [UUID: ScreenSession] = [:]
    /// The sessions let go of, held without keeping them: a list leaving with its screen, or the screen's view, keeps
    /// one alive, and letting the runtime go ends the lists still running in it.
    @ObservationIgnored private var releasedSessions: [WeakSession] = []
    @ObservationIgnored private var themes: [Identifier: Theme] = [:]
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var networkTask: Task<Void, Never>?
    /// Whether the host shows the app: sources listen only then.
    @ObservationIgnored private(set) var isRunning = false
    /// Whether the run ended for good, and so never starts again.
    @ObservationIgnored private(set) var isEnded = false
    /// The action lists started outside any screen, such as a tab's, by a number of their own.
    @ObservationIgnored private var tasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var nextTask = 0

    /// A runtime of `app`, configured by `configuration`, keeping the app state declared `persist` in `keptState`, as
    /// the ``HostedApp`` that owns it chose; nil keeps nothing.
    init(app: ValidatedApp, configuration: RendererConfiguration, keptState: PersistedState?) {
        var log = configuration.log
        log.category = "renderer"
        self.app = app
        self.configuration = configuration
        self.log = log
        let types = TypeCatalog(app)
        self.types = types
        content = ContentDecoder(app: app, log: configuration.log)
        var initial: [Identifier: Value] = [:]
        for (key, declaration) in app.manifest.state { initial[key] = app.initialValue(of: declaration) }
        appState = StateStore(
            scope: .app,
            declarations: app.manifest.state,
            initialValues: initial,
            types: types,
            stringLength: app.limits.stateStringLength,
            saving: keptState.map {
                KeptStateSaving(
                    state: $0,
                    delay: configuration.limits.keptStateDelay,
                    stopwatch: configuration.stopwatch
                )
            },
            log: configuration.log
        )
        var settings: [String: Value] = [:]
        for (key, value) in app.settingsDefaults { settings[key.rawValue] = value }
        defaultSettings = settings
        self.settings = .record(settings)
        environment = EnvironmentModel(now: configuration.startDate + configuration.stopwatch.elapsed)
        navigation = NavigationModel(app.manifest.navigation, limits: configuration.limits, log: configuration.log)
        evaluator = FormulaEvaluator(limits: app.limits)
        throttle = LogThrottle(
            stopwatch: configuration.stopwatch,
            interval: configuration.limits.repeatedLogInterval
        )
        themeID = app.manifest.themes.defaultTheme
        runner = ActionRunner(runtime: self)
        theme = makeTheme(themeID)
        if let client = configuration.backends {
            remoteSettings = RemoteSettings(
                app: app,
                client: client,
                store: configuration.keptState,
                storeKey: configuration.keptStateKey.map { "\($0).settings" },
                stopwatch: configuration.stopwatch,
                startDate: configuration.startDate,
                limits: configuration.limits,
                log: configuration.log,
                randomUnit: configuration.randomUnit
            ) { [weak self] values in self?.applySettings(values) }
            remoteSettings?.restore()
        }
        for root in navigation.roots.values { prepare(root) }
        noteTimeLimitsLongerThanARun()
    }

    isolated deinit {
        end()
    }

    /// Ends the run for good, as letting it go and a data wipe do: saves the kept app state still waiting, then closes
    /// it, so nothing written after is ever kept; stops the clock, the sources, the network watch and the settings
    /// fetch; and cancels every list it or its screens started, a list leaving with its screen too. Once ended, the run
    /// never starts again, and no list starts in it: a screen torn down after a wipe can't run its `disappear` and
    /// keep state from before it.
    func end() {
        guard !isEnded else { return }
        stop()
        isEnded = true
        appState.saveKept()
        appState.close()
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        for session in sessions.values { session.end() }
        for released in releasedSessions { released.session?.end() }
        releasedSessions.removeAll()
        log.debug("Ended the run for good: \(sessions.count) screen(s)")
    }

    // MARK: Sessions

    /// The session of `instance` if it has one; nil before it's prepared and once it's let go. Never makes one, so a
    /// view's body can ask.
    func existingSession(for instance: ScreenInstance) -> ScreenSession? {
        sessions[instance.id]
    }

    /// The session of `instance`, made the first time it's prepared: its state at its initial values, and its data
    /// sources listening while the runtime runs. Nil for a native screen, which holds no session.
    @discardableResult
    package func prepare(_ instance: ScreenInstance) -> ScreenSession? {
        if let session = sessions[instance.id] { return session }
        guard let definition = app.screens[instance.screen] else { return nil }
        var initial: [Identifier: Value] = [:]
        for (key, declaration) in definition.state { initial[key] = app.initialValue(of: declaration) }
        let store = StateStore(
            scope: .screen,
            declarations: definition.state,
            initialValues: initial,
            types: types,
            stringLength: app.limits.stateStringLength,
            log: configuration.log
        )
        let session = ScreenSession(instance: instance, definition: definition, store: store)
        sessions[instance.id] = session
        log.debug("Made the session of screen \(public: instance.screen)")
        if isRunning { startSources(of: session) }
        return session
    }

    /// Lets go of the sessions of screens no longer on any stack: their state ends with them, and the lists still
    /// running in them stop, except a list leaving with its screen, which runs on until it ends or the runtime goes.
    func releaseSessions() {
        let live = navigation.liveInstances
        releasedSessions.removeAll { $0.session == nil }
        for (id, session) in sessions where !live.contains(id) {
            session.stop()
            sessions[id] = nil
            releasedSessions.append(WeakSession(session: session))
            log.debug("Let go of the session of screen \(public: session.instance.screen)")
        }
    }

    /// Runs `work` as a task the runtime owns, for a list started outside any screen; letting the runtime go cancels
    /// it. Nil, running nothing, once the run has ended.
    @discardableResult
    func run(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard !isEnded else { return nil }
        let number = nextTask
        nextTask += 1
        let task = Task { [weak self] in
            await work()
            self?.tasks[number] = nil
        }
        tasks[number] = task
        return task
    }

    /// Starts a listener for each source `session`'s screen names, asking the data loader with arguments computed in
    /// the screen's scope, and again when what they read changes.
    private func startSources(of session: ScreenSession) {
        guard !session.isListening, let definition = session.definition else { return }
        var dataLog = configuration.log
        dataLog.category = "renderer.data"
        for name in definition.data.keys.sorted() {
            guard let request = definition.data[name], let cell = session.sources[name] else { continue }
            guard let source = app.source(named: request.source),
                  let valueType = app.valueType(of: source, in: request.source.namespace) else {
                cell.report(.failed(.failed))
                dataLog.warning("Source \(public: name) failed: the app has no such source")
                continue
            }
            let listener = SourceListener(
                name: name,
                cell: cell,
                source: request.source,
                definition: source,
                valueType: valueType,
                isSensitive: app.isSensitive(data: name, on: session.instance.screen),
                arguments: { [weak self, weak session] in
                    guard let self, let session else { return nil }
                    return self.arguments(of: request, in: session)
                },
                loader: configuration.data,
                decoder: content,
                pagedListLength: app.isPaged(source) ? configuration.limits.rowsPerList : nil,
                delay: configuration.limits.sourceArgumentsDelay,
                stopwatch: configuration.stopwatch,
                throttle: throttle,
                log: configuration.log
            )
            session.listen(listener)
        }
    }

    /// The arguments `request` gives its source, computed in `session`'s scope; nil when one has no value.
    private func arguments(
        of request: ScreenDefinition.DataRequest,
        in session: ScreenSession
    ) -> [Identifier: Value]? {
        let context = ScreenContext(runtime: self, session: session)
        var values: [Identifier: Value] = [:]
        for (parameter, argument) in request.arguments {
            guard let value = context.argument(argument, locals: LocalScope()) else { return nil }
            values[parameter] = value
        }
        return values
    }

    /// Writes that `instance` showed or hid: at notice under "renderer.screens", by the screen's identifier, never its
    /// arguments.
    func noteScreen(_ instance: ScreenInstance, isShown: Bool) {
        var log = configuration.log
        log.category = "renderer.screens"
        log.notice("\(public: isShown ? "Showed" : "Hid") screen \(public: instance.screen)")
    }

    // MARK: Theme

    /// The theme `id` describes, made once: its family in its brand's colours, or the family's own colours when the
    /// brand's don't read.
    private func makeTheme(_ id: Identifier) -> Theme {
        if let theme = themes[id] { return theme }
        guard let definition = app.themes[id] else { return .glass }
        let made = ThemeBuilder.theme(for: definition)
        if made.problems > 0 {
            log.warning("The theme \(public: id) fell back to its family's colours: \(made.problems) problem(s)")
        }
        themes[id] = made.theme
        return made.theme
    }

    /// Wears the theme `id`, one of the manifest's choices. Returns false, changing nothing, for any other.
    @discardableResult
    func chooseTheme(_ id: Identifier) -> Bool {
        let themes = app.manifest.themes
        guard id == themes.defaultTheme || themes.choices.contains(id), app.themes[id] != nil else {
            log.warning("Refused the theme \(public: id): it isn't one of the app's choices")
            return false
        }
        guard id != themeID else { return true }
        themeID = id
        theme = makeTheme(id)
        log.notice("Chose the theme \(public: id)")
        return true
    }

    // MARK: Settings

    /// Puts `values`, accepted remote settings, in place of their defaults; every other setting keeps its default.
    private func applySettings(_ values: [Identifier: Value]) {
        var record = defaultSettings
        for (key, value) in values { record[key.rawValue] = value }
        let applied = Value.record(record)
        if applied != settings { settings = applied }
    }

    // MARK: The clock

    /// Runs the app while its host shows: moves `env.now` on with the app's clock, and starts every live screen's
    /// sources again, until ``stop()``.
    package func start() {
        guard !isRunning, !isEnded else { return }
        isRunning = true
        for root in navigation.roots.values { prepare(root) }
        for session in sessions.values { startSources(of: session) }
        log.debug("Started: \(sessions.count) screen(s) listening, the clock every \(configuration.limits.clockTick)")
        let stopwatch = configuration.stopwatch
        let tick = configuration.limits.clockTick
        let start = configuration.startDate
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await stopwatch.sleep(for: tick)
                } catch {
                    return
                }
                self?.environment.now = start + stopwatch.elapsed
            }
        }
        if let network = configuration.network {
            networkTask = Task { [weak self] in
                for await path in network.pathUpdates() {
                    guard let self else { return }
                    let isOnline = path.isAvailable
                    if environment.isOnline != isOnline {
                        environment.isOnline = isOnline
                        log.notice("The device is \(public: isOnline ? "online" : "offline")")
                    }
                }
            }
        }
        remoteSettings?.start()
    }

    /// Pauses the app while its host doesn't show: saves the kept app state still waiting out its delay, and stops the
    /// clock and every screen's sources, keeping every screen's state and the lists still running, until ``start()``.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        appState.saveKept()
        clockTask?.cancel()
        clockTask = nil
        networkTask?.cancel()
        networkTask = nil
        remoteSettings?.stop()
        for session in sessions.values { session.stopListening() }
        log.debug("Stopped: the clock and \(sessions.count) screen(s)' sources")
    }
}

/// A session let go of, held without keeping it.
@MainActor
private struct WeakSession {
    weak var session: ScreenSession?
}

extension Date {
    /// The moment `duration` after this one.
    static func + (date: Date, duration: Duration) -> Date {
        let (seconds, attoseconds) = duration.components
        return date.addingTimeInterval(Double(seconds) + Double(attoseconds) / 1e18)
    }
}
