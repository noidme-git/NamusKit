import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI

/// Runs a running app's actions: the lists its nodes', screens' and alerts' events hold.
///
/// A list runs in order. An action whose `if` is false or has no value is skipped. An action that finishes later (a
/// capability, a reload) runs its `then` with `result`, or its `catch` with `error.kind`, then its `finally`; a
/// refusal or a failure with no `catch` shows the renderer's own words instead. Each node's event runs one list at a
/// time: a second tap while the first list still runs is dropped, which stops a double purchase.
///
/// A capability, anything that reaches outside the app, is checked in order before it runs, and the first check that
/// fails refuses it (see ``Refusal``): declared in the manifest, registered in this binary, allowed by the app's
/// ``CapabilityPolicy``, started by a person's own action unless its kit allows any event, given arguments that fit,
/// and not already running when it runs one call at a time. The renderer's own four (`link.open`, `api.send`,
/// `share.show`, `permission.request`) always need a person's action.
///
/// Nothing is checked again that the validator proved: the types of formulas, the run graph, and the remote gate's
/// verdicts, which leave a node a remote setting gates holding no action that navigates, writes state or reaches
/// outside the app.
///
/// It writes under "renderer.actions": at info each list run, by event and node, and each capability that succeeded
/// or was cancelled; at debug each second tap dropped; at warning each refusal, by capability and reason; at error
/// each failure, with the error's summary. Never an argument, a value or a word.
@MainActor
final class ActionRunner {
    /// Where an action list runs: its screen, the names in scope, whether a person started it, how deeply named lists
    /// nest, and the result or error a `then` or `catch` reads.
    struct Origin {
        var session: ScreenSession?
        var locals: LocalScope
        var isUserAction: Bool
        var depth = 0
        var roots = ScreenContext.ActionRoots()
    }

    /// How an action that finishes later ended.
    enum Outcome: Equatable {
        case succeeded(Value)
        case failed(SourceState.ErrorKind)
    }

    /// The capabilities the renderer provides itself.
    static let builtInCapabilities: Set<QualifiedName> = ["api.send", "link.open", "share.show", "permission.request"]
    /// The effects a capability may never have when it runs without a person's action.
    static let guardedEffects: Set<NamusKitLanguage.Capability.Effect> = [
        .money, .communication, .camera, .microphone, .location
    ]

    unowned let runtime: AppRuntime
    let log: Log
    /// The events running outside any screen, such as a tab's.
    private var runningEvents: Set<String> = []
    /// The capabilities that run one call at a time and are running now.
    var runningExclusive: Set<QualifiedName> = []

    init(runtime: AppRuntime) {
        self.runtime = runtime
        var log = runtime.configuration.log
        log.category = "renderer.actions"
        self.log = log
    }

    // MARK: Events

    /// Runs `actions` for a node's `event`, unless the same node's event still runs a list.
    ///
    /// - Returns: The task running the list, or nil when it was dropped.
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
        if let session { session.runningEvents.insert(key) } else { runningEvents.insert(key) }
        log.info("Ran \(public: event) on \(public: path): \(actions.count) action(s)")
        let origin = Origin(session: session, locals: locals, isUserAction: isUserAction)
        return Task {
            await run(actions, from: origin)
            if let session { session.runningEvents.remove(key) } else { runningEvents.remove(key) }
        }
    }

    /// Runs the list a screen's own `event` holds, such as `appear` or a pull to `refresh`, and returns when it ends.
    func run(_ event: ScreenDefinition.Event, of session: ScreenSession) async {
        guard let actions = session.definition?.events[event], !actions.isEmpty else { return }
        log.info("Ran \(public: event.rawValue) on \(public: session.instance.screen): \(actions.count) action(s)")
        await run(actions, from: Origin(session: session, locals: LocalScope(), isUserAction: event.isUserAction))
    }

    /// Runs the actions of an alert's option the person chose: a person's action.
    func choose(_ option: ScreenDefinition.Alert.Option, in session: ScreenSession) {
        session.alert = nil
        guard !option.actions.isEmpty else { return }
        log.info("Ran an alert option on \(public: session.instance.screen): \(option.actions.count) action(s)")
        let origin = Origin(session: session, locals: LocalScope(), isUserAction: true)
        Task { await run(option.actions, from: origin) }
    }

    /// Loads `source` again when the person taps the renderer's own Try Again, under a failed source the definition
    /// gave no `failed` slot.
    func retry(_ source: Identifier, in session: ScreenSession) {
        log.info("Ran retry on \(public: source)")
        let origin = Origin(session: session, locals: LocalScope(), isUserAction: true)
        Task { _ = await load(source, more: false, from: origin) }
    }

    // MARK: Lists

    /// Runs `actions` in order.
    func run(_ actions: [Action], from origin: Origin) async {
        for action in actions {
            await run(action, from: origin)
        }
    }

    private func run(_ action: Action, from origin: Origin) async {
        let context = ScreenContext(runtime: runtime, session: origin.session)
        if let condition = action.condition, !context.isTrue(condition, locals: origin.locals, roots: origin.roots) {
            return
        }
        if let outcome = await outcome(of: action.effect, from: origin) {
            await finish(action, outcome, from: origin)
        } else if !move(action.effect, from: origin) {
            await runInside(action.effect, from: origin, in: context)
        }
    }

    /// Runs an effect that stays in the screen: state, alerts, the theme and named lists.
    private func runInside(_ effect: Action.Effect, from origin: Origin, in context: ScreenContext) async {
        switch effect {
        case .setState(let path, let argument):
            guard let value = context.argument(argument, locals: origin.locals, roots: origin.roots) else {
                log.warning("Skipped a write to \(public: path): its value is unavailable")
                return
            }
            context.write(value, at: path)
        case .resetState(let path):
            context.store(for: path)?.reset(path.key)
        case .showAlert(let alert):
            guard let session = origin.session, session.definition?.alerts[alert] != nil else { return }
            session.alert = alert
        case .chooseTheme(let theme):
            runtime.chooseTheme(theme)
        case .run(let name):
            guard origin.depth < runtime.configuration.limits.runDepth,
                  let list = origin.session?.definition?.actionLists[name] else {
                log.warning("Refused to run \(public: name): too deep, or not on this screen")
                return
            }
            var inner = origin
            inner.depth += 1
            await run(list, from: inner)
        default:
            return
        }
    }

    /// Runs a navigation effect. Returns whether `effect` was one.
    private func move(_ effect: Action.Effect, from origin: Origin) -> Bool {
        let navigation = runtime.navigation
        let moved: Bool
        switch effect {
        case .push(let screen, let arguments):
            navigate(to: screen, arguments: arguments, from: origin) { navigation.push($0) }
            return true
        case .present(let screen, let arguments, let style):
            navigate(to: screen, arguments: arguments, from: origin) { navigation.present($0, style: style) }
            return true
        case .back: moved = navigation.back()
        case .dismiss: moved = navigation.dismiss()
        case .selectTab(let tab): moved = navigation.select(tab: tab)
        default: return false
        }
        if moved { runtime.releaseSessions() }
        return true
    }

    /// Runs an effect that finishes later and has an outcome its `then` and `catch` follow: loading data, and every
    /// capability. Nil for any other effect.
    private func outcome(of effect: Action.Effect, from origin: Origin) async -> Outcome? {
        switch effect {
        case .reload(let source): await load(source, more: false, from: origin)
        case .loadMore(let source): await load(source, more: true, from: origin)
        case .send: refuse("api.send", .unavailable, after: origin)
        case .openLink(let link, let arguments): await openLink(link, arguments: arguments, from: origin)
        case .share: refuse("share.show", .unavailable, after: origin)
        case .requestPermission: refuse("permission.request", .unavailable, after: origin)
        case .capability(let name, let arguments): await call(name, arguments: arguments, from: origin)
        default: nil
        }
    }

    /// Runs `action`'s `then` or `catch` for `outcome`, then its `finally`. With no `catch`, a refusal or failure
    /// shows the renderer's own words.
    private func finish(_ action: Action, _ outcome: Outcome, from origin: Origin) async {
        var inner = origin
        switch outcome {
        case .succeeded(let result):
            inner.roots.result = result
            await run(action.onSuccess, from: inner)
        case .failed(let kind):
            if action.onFailure.isEmpty {
                if kind != .cancelled { origin.session?.notice = kind == .refused ? .unavailable : .failed }
            } else {
                inner.roots.error = .record(["kind": .string(kind.rawValue)])
                await run(action.onFailure, from: inner)
            }
        }
        await run(action.onCompletion, from: origin)
    }

    // MARK: Navigation

    /// Pushes or presents `screen` with `arguments` computed and checked against its parameters. A screen whose
    /// arguments don't fit isn't shown.
    private func navigate(
        to screen: Identifier,
        arguments: [Identifier: ArgumentValue],
        from origin: Origin,
        move: (ScreenInstance) -> Bool
    ) {
        let app = runtime.app
        let parameters: [Identifier: ValueType]
        if let definition = app.screens[screen] {
            parameters = definition.parameters
        } else if let native = app.vocabulary.nativeScreens[screen] {
            parameters = Dictionary(uniqueKeysWithValues: native.parameters.map { ($0.name, $0.type) })
        } else {
            log.warning("Refused to navigate to \(public: screen): the app has no such screen")
            return
        }
        let context = ScreenContext(runtime: runtime, session: origin.session)
        var values: [Identifier: Value] = [:]
        var sensitive: Set<Identifier> = []
        for (name, type) in parameters {
            let value = arguments[name].flatMap { context.argument($0, locals: origin.locals, roots: origin.roots) }
            guard let fitted = value.flatMap({ ValueCoercion.coerce($0, to: type, in: runtime.types) })
                ?? (type.isOptional ? Value.null : nil) else {
                log.warning("Refused to navigate to \(public: screen): the argument \(public: name) has no value")
                return
            }
            values[name] = fitted
            if case .formula(let formula)? = arguments[name], context.isSensitive(formula, locals: origin.locals) {
                sensitive.insert(name)
            }
        }
        let instance = ScreenInstance(screen: screen, arguments: values, sensitiveArguments: sensitive)
        if move(instance) {
            runtime.prepare(instance)
            runtime.releaseSessions()
        }
    }

    // MARK: Data

    private func load(_ source: Identifier, more: Bool, from origin: Origin) async -> Outcome {
        guard let request = origin.session?.sources[source]?.request else { return .failed(.failed) }
        let loader = runtime.configuration.data
        do {
            if more { try await loader.loadMore(request) } else { try await loader.reload(request) }
            return .succeeded(.null)
        } catch is CancellationError {
            return .failed(.cancelled)
        } catch {
            var dataLog = runtime.configuration.log
            dataLog.category = "renderer.data"
            dataLog.error("Source \(public: source) failed to \(public: more ? "load more" : "reload"): \(error)")
            return .failed(.failed)
        }
    }
}
