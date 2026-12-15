import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI

/// Runs a running app's actions: the lists its nodes', screens' and alerts' events hold.
///
/// A list runs in order. An action whose `if` is false or has no value is skipped. An action that finishes later (a
/// capability, a reload) runs its `then` with `result`, or its `catch` with `error.kind`, then its `finally`; a
/// refusal or a failure with no `catch` shows the renderer's own words instead, unless it was cancelled or the person
/// declined the permission prompt it showed, which show nothing. A permission refused before any prompt, as one the
/// person declined before or one Screen Time doesn't allow, says the action isn't available, so a tap never ends in
/// silence. Each node's event runs one list at a time: a second tap while the first list still runs is dropped, which
/// stops a double purchase.
///
/// A capability, anything that reaches outside the app, is checked in order before it runs, and the first check that
/// fails refuses it (see ``Refusal``): declared in the manifest, registered in this binary, allowed by the app's
/// ``CapabilityPolicy``, started by a person's own action unless its kit allows any event, given arguments that fit,
/// granted the system permission it declares, and not already running when it runs one call at a time. The renderer's
/// own four (`link.open`, `api.send`, `share.show`, `permission.request`) always need a person's action, and each runs
/// through the seam the app's configuration gives it, refused as unavailable when there's none. Every wait an action
/// makes has a bound (see ``Wait``). Work outside the app that may never return has a timeout: a capability the one
/// its registration states, or the limits' `capabilityTimeout` when it states none, which is also what the system's
/// status of a permission and the app's routes opening a link have; a source's reload the limits' `loadTimeout`; and
/// either one reading an endpoint that declares a `timeout` that one. Once it passes, the action fails and frees its
/// node; a capability that runs one call at a time keeps its slot until the call really ends, and a result that comes
/// after is dropped and noted, as is one that comes after its list was cancelled. A person isn't hurried: a link's
/// question and the system opening the link, a permission's prompt and the share sheet wait for them, and so does a
/// capability that waits on the person and states it has no timeout; each ends when they answer, or when its screen
/// leaves, and none starts in a list that runs as its screen leaves, where no one would answer it: there the action
/// ends at once, cancelled.
///
/// A capability's result reaches `then` only as the runtime's `ContentDecoder` rebuilds it, as content of its declared
/// type: a kit's Swift built it, often from what people sent, so it's held to every rule content from the network is,
/// and one that doesn't fit as a whole fails the action.
///
/// A run its budget ends (see below) stops where it is, as a cancelled one does: no `then`, `catch` or `finally` runs
/// after, because a `finally` that ran could start the very lists the budget stopped. A definition mustn't count on its
/// `finally` to undo state when a run takes a thousand actions or all its time; the log notes the run at warning.
///
/// Nothing is checked again that the validator proved: the types of formulas, the run graph, and the remote gate's
/// verdicts, which leave a node a remote setting gates holding no action that navigates, writes state or reaches
/// outside the app.
///
/// A list belongs to where it started: a screen's session owns the lists its nodes, alerts and events start, and the
/// runtime owns the ones a tab starts. Stopping either cancels them, and a list checks before each action that it's
/// still live, so a list whose screen the person left, or whose app's host went, ends quietly instead of pushing,
/// presenting or waiting for a person who will never see the question. The runner holds the runtime weakly: once the
/// host lets the runtime go, nothing more runs.
///
/// A run is bounded three ways: named lists nest at most the limits' `runDepth`, and the whole run, every list nested
/// in it counted, takes at most the limits' `actionsPerRun` actions and their `timePerRun` on the app's clock, less the
/// time it waits on the person (see ``RunBudget``), so lists that each run many others, or wait many times, can't
/// multiply without end. Each wait for work outside the app ends by the run's time at the latest, as cancelled when
/// the run's time is what ends it. A run its budget ends says so on its screen too, with the renderer's own words,
/// so it never ends in silence. A change handler can't feed itself either: only a person's edit through a bound
/// control runs a node's `change`, never a `state.set`.
///
/// One rule holds for a list that runs as its screen leaves (a ``RunningList`` that is leaving): it may write state
/// and call capabilities, but never navigate, show an alert or the renderer's own words, or ask the person anything,
/// so an action that would wait on their answer, a link's question or a capability that states no timeout among
/// them, ends at once, cancelled. A screen's `disappear` list is one from its start, whether the screen left every
/// stack or is only covered. A list becomes one when its own navigation takes its screen off every stack: the actions
/// after its `navigate.back` or `navigate.dismiss`, and the `finally` around them, still run, held to the rule. Its
/// session's stopping spares it, and letting the runtime go cancels it, as it does every other list.
///
/// It writes under "renderer.actions": at info each list run, by event and node, each permission asked for, and each
/// capability that succeeded or was cancelled; at debug each second tap dropped, each list that ended because its
/// screen went, each list whose own navigation took its screen away, and each capability that ended after its call
/// was cancelled; at warning each refusal, by capability and reason, each capability that ended after its timeout,
/// the items of a capability's result dropped as not fitting, each action that names something the screen doesn't
/// hold, each navigation or alert a leaving list asked for, and each run its budget ended, by the bound it reached; at
/// error each failure, with the error's summary. Never an argument, a value or a word.
@MainActor
final class ActionRunner {
    /// Where an action list runs: its screen, the names in scope, whether a person started it, how deeply named lists
    /// nest, the result or error a `then` or `catch` reads, the list as it runs, and what its run may still spend.
    @MainActor
    struct Origin {
        var session: ScreenSession?
        var locals: LocalScope
        var isUserAction: Bool
        var depth = 0
        var roots = ScreenContext.ActionRoots()
        /// The list as it runs, shared with the lists nested in it, so a navigation deep in a `then` makes the rest of
        /// the outer list leaving too.
        var list = RunningList()
        /// What the run may still spend, shared with the lists nested in it.
        let budget: RunBudget

        /// Whether the list may move the person or ask them anything: navigate, show an alert or the renderer's own
        /// words, or ask about a link. Only a list that isn't leaving, on a screen still on a stack or on none, may.
        var mayInteract: Bool {
            !list.isLeaving && session?.isStopped != true
        }

        /// Whether a person can still answer what the list would ask them now: it may interact, and it hasn't been
        /// cancelled. A wait on the person starts only then (see ``ActionRunner/Wait/onThePerson``), so nothing waits
        /// for an answer no one will give.
        var canAskThePerson: Bool {
            mayInteract && !Task.isCancelled
        }
    }

    /// How an action that finishes later ended.
    enum Outcome: Equatable {
        /// It succeeded, with the result `then` reads as `result`.
        case succeeded(Value)
        /// It was refused, cancelled or failed, as a `catch` reads `error.kind`. `isPersonsChoice` marks an end the
        /// person chose during the action, by declining the permission prompt it showed.
        case failed(DataSourceState.ErrorKind, isPersonsChoice: Bool = false)

        /// What the screen says when the action has no `catch`: that it isn't available when it was refused, a
        /// permission refused before any prompt among them, so a tap never ends in silence, and that it didn't work
        /// when it failed. Nil, saying nothing, when it succeeded or was cancelled, or the person chose how it ended.
        var notice: Notice? {
            guard case .failed(let kind, let isPersonsChoice) = self, !isPersonsChoice else { return nil }
            return switch kind {
            case .cancelled: nil
            case .refused, .permissionDenied: .unavailable
            case .failed, .offline: .failed
            }
        }
    }

    /// Why the runner stopped waiting for work outside the app, as its `Deadline` throws it. Only the runner throws
    /// it, so an `Ending` the work throws itself, from a time limit of its own, stays the work's failure and is never
    /// taken for the runner's timeout.
    enum StoppedWaiting: Error {
        /// The runner's time limit passed.
        case timedOut
        /// The list was cancelled first.
        case cancelled

        /// Why the runner stopped, from why its `Deadline` did.
        init(_ ending: Deadline.Ending) {
            self = switch ending {
            case .timedOut: .timedOut
            case .cancelled: .cancelled
            }
        }
    }

    /// The capabilities the renderer provides itself.
    static let builtInCapabilities: Set<QualifiedName> = ["api.send", "link.open", "share.show", "permission.request"]
    /// The effects a capability may never have when it runs without a person's action.
    static let guardedEffects: Set<NamusKitLanguage.Capability.Effect> = [
        .money, .communication, .camera, .microphone, .location
    ]

    /// The running app; nil once its host let it go.
    private(set) weak var runtime: AppRuntime?
    let log: Log
    /// The events running outside any screen, such as a tab's.
    var runningEvents: Set<String> = []
    /// The capabilities that run one call at a time and are running now.
    var runningExclusive: Set<QualifiedName> = []

    init(runtime: AppRuntime) {
        self.runtime = runtime
        var log = runtime.configuration.log
        log.category = "renderer.actions"
        self.log = log
    }

    // MARK: Lists

    /// How many actions a run takes between the times it lets the main actor draw and handle other work.
    static let actionsPerYield = 32

    /// Runs `actions` in order, while the list is live and its run has budget left.
    func run(_ actions: [Action], from origin: Origin) async {
        for action in actions {
            guard await mayTakeAction(origin) else { return }
            await run(action, from: origin)
        }
    }

    /// Whether the run `origin` belongs to may take its next action: it's live, and its budget has an action and time
    /// left. Every ``actionsPerYield`` actions it first lets the main actor go, so a long run never holds the screen
    /// still.
    private func mayTakeAction(_ origin: Origin) async -> Bool {
        let budget = origin.budget
        if budget.actionsTaken > 0, budget.actionsTaken.isMultiple(of: Self.actionsPerYield) { await Task.yield() }
        return isLive(origin) && goesOn(origin, budget.takeAction())
    }

    /// Whether the run `origin` belongs to goes on once an effect it waited for has ended: it's live, and has time
    /// left. A run whose time the wait spent ends here, and says so, as ``goesOn(_:_:)`` does, so a run its time cut
    /// short never ends in silence, whatever would have come next.
    func goesOnAfterAWait(_ origin: Origin) -> Bool {
        isLive(origin) && goesOn(origin, origin.budget.nextStep())
    }

    /// Whether `step` lets the run `origin` belongs to go on. A budget spent now ends the run where it is: it writes so
    /// at warning, once, naming the bound it reached as ``RendererLimits`` does, `actionsPerRun` or `timePerRun`, a
    /// token that stays the same whatever the bound's value, and has the screen say the action didn't work, so a run
    /// its budget cut short never ends in silence.
    private func goesOn(_ origin: Origin, _ step: RunBudget.Step) -> Bool {
        switch step {
        case .goesOn:
            return true
        case .ended:
            return false
        case .ends(.actions(let limit)):
            log.warning("Ended a run at actionsPerRun: it took the \(limit) actions one run may take")
        case .ends(.time(let limit)):
            log.warning("Ended a run at timePerRun: it took the \(limit) one run may take")
        }
        say(.failed, from: origin)
        return false
    }

    /// Has `origin`'s screen say `notice`, the renderer's own words; a list running as its screen leaves says nothing.
    private func say(_ notice: Notice, from origin: Origin) {
        guard let session = origin.session else { return }
        if origin.mayInteract {
            session.notice = notice
        } else {
            log.debug("Didn't say an action failed: its list runs as its screen leaves")
        }
    }

    /// Whether a list started from `origin` may run its next action: its task isn't cancelled, the run is still there
    /// and hasn't ended, and its screen is still on a stack, or the list is leaving with it. Writes at debug when it
    /// ends a list.
    func isLive(_ origin: Origin) -> Bool {
        let isGone = Task.isCancelled || runtime?.isEnded != false
            || (origin.session?.isStopped == true && !origin.list.isLeaving)
        if isGone { log.debug("Ended an action list: its screen or the app has gone") }
        return !isGone
    }

    // The runtime is read afresh at each step and never held across a suspension, so a list waiting on a capability
    // or a person never keeps a released runtime alive.

    private func run(_ action: Action, from origin: Origin) async {
        guard isTrue(action.condition, from: origin) else { return }
        if let outcome = await outcome(of: action.effect, from: origin) {
            await finish(action, outcome, from: origin)
        } else if !move(action.effect, from: origin), let list = runInside(action.effect, from: origin) {
            var inner = origin
            inner.depth += 1
            await run(list, from: inner)
        }
    }

    /// Whether the action's `if` holds: true when it has none, false when it has no value or the runtime has gone.
    private func isTrue(_ condition: Formula?, from origin: Origin) -> Bool {
        guard let condition else { return true }
        guard let runtime else { return false }
        return ScreenContext(runtime: runtime, session: origin.session)
            .isTrue(condition, locals: origin.locals, roots: origin.roots)
    }

    /// Runs an effect that stays in the screen: state, alerts and the theme. Returns the named list a `run` effect
    /// names, for the caller to run nested; nil for every other effect.
    private func runInside(_ effect: Action.Effect, from origin: Origin) -> [Action]? {
        guard let runtime else { return nil }
        let context = ScreenContext(runtime: runtime, session: origin.session)
        switch effect {
        case .setState(let path, let argument):
            guard let value = context.argument(argument, locals: origin.locals, roots: origin.roots) else {
                log.warning("Skipped a write to \(public: path): its value is unavailable")
                return nil
            }
            context.write(value, at: path)
        case .resetState(let path):
            context.store(for: path)?.reset(path.key)
        case .showAlert(let alert):
            guard let session = origin.session, session.definition?.alerts[alert] != nil else {
                log.warning("Skipped the alert \(public: alert): the screen doesn't hold it")
                return nil
            }
            guard origin.mayInteract else {
                log.warning("Skipped the alert \(public: alert): its list runs as its screen leaves")
                return nil
            }
            session.alert = alert
        case .chooseTheme(let theme):
            runtime.chooseTheme(theme)
        case .run(let name):
            guard origin.depth < runtime.configuration.limits.runDepth,
                  let list = origin.session?.definition?.actionLists[name] else {
                log.warning("Refused to run \(public: name): too deep, or not on this screen")
                return nil
            }
            return list
        default:
            break
        }
        return nil
    }

    /// Runs an effect that finishes later and has an outcome its `then` and `catch` follow: loading data, and every
    /// capability. Nil for any other effect.
    private func outcome(of effect: Action.Effect, from origin: Origin) async -> Outcome? {
        switch effect {
        case .reload(let source): await load(source, more: false, from: origin)
        case .loadMore(let source): await load(source, more: true, from: origin)
        case .send(let endpoint, let arguments): await send(endpoint, arguments: arguments, from: origin)
        case .openLink(let link, let arguments): await openLink(link, arguments: arguments, from: origin)
        case .share(let content): await share(content, from: origin)
        case .requestPermission(let permission): await requestPermission(permission, from: origin)
        case .capability(let name, let arguments): await call(name, arguments: arguments, from: origin)
        default: nil
        }
    }

    /// Runs `action`'s `then` or `catch` for `outcome`, then its `finally`, once the run is live and has time left for
    /// them. `then` reads the result as sensitive as the language's one rule makes it, so what it shows or passes on is
    /// redacted as the validator proved. With no `catch`, the screen shows the outcome's ``Outcome/notice``, the
    /// renderer's own words, when it has one.
    private func finish(_ action: Action, _ outcome: Outcome, from origin: Origin) async {
        guard goesOnAfterAWait(origin) else { return }
        var inner = origin
        switch outcome {
        case .succeeded(let value):
            guard let result = result(value, of: action.effect, from: origin) else { return }
            inner.roots.result = result
            await run(action.onSuccess, from: inner)
        case .failed(let kind, _):
            if action.onFailure.isEmpty {
                if let notice = outcome.notice { say(notice, from: origin) }
            } else {
                inner.roots.error = .record(["kind": .string(kind.rawValue)])
                await run(action.onFailure, from: inner)
            }
        }
        await run(action.onCompletion, from: origin)
    }

    /// What `then` reads as `result` once `effect` gave `value` (see `ScreenContext.result(_:of:locals:roots:)`); nil
    /// once the runtime has gone.
    private func result(_ value: Value, of effect: Action.Effect, from origin: Origin) -> ScreenContext.ActionResult? {
        guard let runtime else { return nil }
        let context = ScreenContext(runtime: runtime, session: origin.session)
        return context.result(value, of: effect, locals: origin.locals, roots: origin.roots)
    }
}
