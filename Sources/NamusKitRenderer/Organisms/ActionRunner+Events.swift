import NamusKitCore
import NamusKitLanguage

// How runs start: one entry for each kind of event, a node's, a screen's own, an alert option's and the renderer's own
// Try Again, each a run with a budget of its own.
extension ActionRunner {
    /// Runs `actions` for a node's `event`, unless the same node's event still runs a list, as a task its screen's
    /// session owns, or the runtime outside a screen.
    ///
    /// - Returns: The task running the list, or nil when it was dropped or its screen has gone.
    @discardableResult
    func perform(
        _ actions: [Action],
        event: String,
        at path: String,
        locals: LocalScope,
        in session: ScreenSession?,
        isUserAction: Bool
    ) -> Task<Void, Never>? {
        let key = "\(path)|\(locals.rowKeys.joined(separator: "/"))|\(event)"
        let isRunning = session.map { $0.runningEvents.contains(key) } ?? runningEvents.contains(key)
        guard !isRunning else {
            log.debug("Dropped \(public: event) on \(public: path): its list still runs")
            return nil
        }
        guard let origin = newRun(in: session, locals: locals, isUserAction: isUserAction),
              let task = own(origin, { [self] in
                  await run(actions, from: origin)
                  if let session { session.runningEvents.remove(key) } else { runningEvents.remove(key) }
              }) else {
            log.debug("Dropped \(public: event) on \(public: path): its screen has gone")
            return nil
        }
        if let session { session.runningEvents.insert(key) } else { runningEvents.insert(key) }
        log.info("Ran \(public: event) on \(public: path): \(actions.count) action(s)")
        return task
    }

    /// The origin of a new run in `session`, or outside any screen, with a budget of its own from the limits, starting
    /// now; nil once the app has gone.
    private func newRun(
        in session: ScreenSession?,
        locals: LocalScope = LocalScope(),
        isUserAction: Bool,
        list: RunningList = RunningList()
    ) -> Origin? {
        guard let configuration = runtime?.configuration else { return nil }
        let budget = RunBudget(configuration.limits, on: configuration.stopwatch)
        return Origin(session: session, locals: locals, isUserAction: isUserAction, list: list, budget: budget)
    }

    /// Starts `work` as a task `origin`'s session owns, or the runtime when it has none; nil when the session has
    /// stopped and the list isn't leaving, or the runtime has gone.
    private func own(_ origin: Origin, _ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        if let session = origin.session { return session.run(origin.list, work) }
        return runtime?.run(work)
    }

    /// Runs the list a screen's own `event` holds, such as `appear` or a pull to `refresh`, and returns when it ends.
    ///
    /// `disappear` is leaving from its start, whether the screen left every stack or is only covered: it may write
    /// state and call capabilities, but never navigate or ask the person anything.
    ///
    /// - Parameter list: The list as it runs; a new one, leaving for `disappear`, when nil.
    func run(_ event: ScreenDefinition.Event, of session: ScreenSession, as list: RunningList? = nil) async {
        guard let actions = session.definition?.events[event], !actions.isEmpty else { return }
        let list = list ?? RunningList(isLeaving: event == .disappear)
        guard let origin = newRun(in: session, isUserAction: event.isUserAction, list: list),
              list.isLeaving || !session.isStopped else {
            log.debug("Skipped \(public: event.rawValue) on \(public: session.instance.screen): the screen has gone")
            return
        }
        log.info("Ran \(public: event.rawValue) on \(public: session.instance.screen): \(actions.count) action(s)")
        await run(actions, from: origin)
    }

    /// Starts the list a screen's own `event` holds as a task the screen's session owns, as `appear` and `disappear`
    /// do from the screen's view. A `disappear` list starts even once the session has stopped, and stopping doesn't
    /// cancel it.
    @discardableResult
    func start(_ event: ScreenDefinition.Event, of session: ScreenSession) -> Task<Void, Never>? {
        let list = RunningList(isLeaving: event == .disappear)
        return session.run(list) { [self] in await run(event, of: session, as: list) }
    }

    /// Runs the actions of an alert's option the person chose: a person's action.
    ///
    /// - Returns: The task running them, or nil when the option holds none or the screen has gone.
    @discardableResult
    func choose(_ option: ScreenDefinition.Alert.Option, in session: ScreenSession) -> Task<Void, Never>? {
        session.alert = nil
        guard !option.actions.isEmpty, let origin = newRun(in: session, isUserAction: true) else { return nil }
        let task = session.run(origin.list) { [self] in await run(option.actions, from: origin) }
        if task != nil {
            log.info("Ran an alert option on \(public: session.instance.screen): \(option.actions.count) action(s)")
        }
        return task
    }

    /// Loads `source` again when the person taps the renderer's own Try Again, under a failed source the definition
    /// gave no `failed` slot. The tap is a run of its own, held to its budget as an action's run is: when the run's
    /// time cuts the reload, the run ends there and says so, in the log and on the screen.
    ///
    /// - Returns: The task loading it, or nil when the screen has gone.
    @discardableResult
    func retry(_ source: Identifier, in session: ScreenSession) -> Task<Void, Never>? {
        guard let origin = newRun(in: session, isUserAction: true) else { return nil }
        let task = session.run(origin.list) { [self] in
            _ = await load(source, more: false, from: origin)
            _ = goesOnAfterAWait(origin)
        }
        if task != nil { log.info("Ran retry on \(public: source)") }
        return task
    }
}
