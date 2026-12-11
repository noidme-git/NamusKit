import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import Observation

/// One data source of a screen, observed on its own, so a view that reads `data.products` draws again when that
/// source changes and not when another does.
@MainActor
@Observable
final class SourceCell {
    /// The source's state now, as its ``SourceListener`` let it in.
    var state: DataSourceState
    /// What the source was last asked for; nil when its arguments had no value, which leaves it failed.
    @ObservationIgnored var request: DataSourceRequest?

    @ObservationIgnored private var hasReported = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    init(_ state: DataSourceState) {
        self.state = state
    }

    /// Takes the state the loader reported.
    func report(_ state: DataSourceState) {
        self.state = state
        markReported()
    }

    /// Notes the loader reported, or stopped without reporting, and wakes whoever waits for it.
    func markReported() {
        hasReported = true
        let waiting = waiters
        waiters.removeAll()
        for waiter in waiting { waiter.resume() }
    }

    /// Returns once the loader first reported, or stopped.
    func firstReport() async {
        guard !hasReported else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

/// Something the renderer shows over a screen in its own words.
enum Notice: String, Hashable, Sendable, Identifiable {
    /// A capability was refused and its action has no `catch`: "This action isn't available".
    case unavailable
    /// An action failed and has no `catch`: "That didn't work".
    case failed

    var id: String { rawValue }
}

/// A link that leads out of the app, waiting for the person to confirm it.
struct PendingLink: Identifiable {
    /// Where the link goes: the address, and the host the person is told it opens, as NamusKitUI decides it for every
    /// link a person is asked about.
    let destination: LinkDestination
    /// Takes the person's answer.
    let answer: CheckedContinuation<Bool, Never>

    var id: URL { destination.url }
}

/// One action list as it runs, shared with the lists nested in it: its `then`, `catch` and `finally`, and the named
/// lists it runs.
///
/// A list is leaving while it runs as its screen leaves: the screen's own `disappear`, or the rest of a list after its
/// own navigation took its screen off every stack, its `finally` too. A leaving list may still write state and call
/// capabilities, but it never navigates or asks the person anything, and its screen's session doesn't cancel it
/// when the session stops.
///
/// It counts the actions the run takes, across every list nested in it, so one budget bounds the whole run however
/// its lists fan out.
@MainActor
final class RunningList {
    /// Whether the list runs as its screen leaves.
    var isLeaving: Bool
    /// How many actions the run has taken, its nested lists' too.
    private(set) var actionsTaken = 0
    /// Whether the run took every action its budget allows, and so ended.
    private(set) var isSpent = false

    init(isLeaving: Bool = false) {
        self.isLeaving = isLeaving
    }

    /// Takes one action from a budget of `budget`. Returns false, taking none, once the run has taken them all: the
    /// first such call marks the run spent.
    func takeAction(within budget: Int) -> Bool {
        guard actionsTaken < budget else {
            isSpent = true
            return false
        }
        actionsTaken += 1
        return true
    }
}

/// What one screen instance holds while it's on a stack: its state, its data sources, the alerts it shows, and the
/// action lists still running in it.
///
/// A session owns the tasks it starts. Its sources listen while the app shows (``listen(_:)`` and
/// ``stopListening()``), and ``stop()`` ends it for good when its screen leaves every stack: it
/// stops its sources, cancels the action lists still running in it, and answers a link still waiting with no, so
/// nothing a gone screen started can push, present or wait for a person who will never see it. Only a list leaving
/// with its screen (``RunningList``) runs on, held to what a leaving list may do, until it ends or the run that let
/// the session go ends itself (``end()``), after which no list starts in it.
@MainActor
@Observable
final class ScreenSession {
    /// The instance.
    let instance: ScreenInstance
    /// The screen's definition; nil for a native screen.
    let definition: ScreenDefinition?
    /// The screen's state.
    @ObservationIgnored let store: StateStore
    /// The screen's data sources, by the name formulas read them under.
    @ObservationIgnored let sources: [Identifier: SourceCell]

    /// The declared alert shown; nil when none is.
    var alert: Identifier?
    /// The renderer's own notice shown; nil when none is.
    var notice: Notice?
    /// The link waiting for the person to confirm leaving the app; nil when none is.
    var pendingLink: PendingLink?

    /// The events whose lists still run, so a second tap waits for none.
    @ObservationIgnored var runningEvents: Set<String> = []
    /// Whether the session stopped: its screen left every stack.
    @ObservationIgnored private(set) var isStopped = false
    /// Whether the session ended with its run: no list runs in it again, not even one leaving with its screen.
    @ObservationIgnored private(set) var isEnded = false
    /// Whether its sources are listening.
    var isListening: Bool { !listeners.isEmpty }
    /// What listens to the data sources while the app shows.
    @ObservationIgnored private(set) var listeners: [SourceListener] = []
    /// The action lists running in the screen, with their tasks, by a number of their own.
    @ObservationIgnored private var lists: [Int: (task: Task<Void, Never>, list: RunningList)] = [:]
    @ObservationIgnored private var nextTask = 0

    init(instance: ScreenInstance, definition: ScreenDefinition?, store: StateStore) {
        self.instance = instance
        self.definition = definition
        self.store = store
        var sources: [Identifier: SourceCell] = [:]
        for name in (definition?.data ?? [:]).keys {
            sources[name] = SourceCell(.loading)
        }
        self.sources = sources
    }

    /// Starts `listener`, one of the screen's sources, until the session stops listening.
    func listen(_ listener: SourceListener) {
        guard !isStopped else { return }
        listeners.append(listener)
        listener.start()
    }

    /// Returns once every source asked for has reported its first state, or stopped.
    func settled() async {
        for cell in sources.values where cell.request != nil {
            await cell.firstReport()
        }
    }

    /// Runs `work`, the action list `list`, as one of the screen's own tasks, which ``stop()`` cancels unless the list
    /// is leaving; nil, running nothing, once the session has stopped and the list isn't leaving, or once it ended.
    @discardableResult
    func run(_ list: RunningList, _ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard !isEnded, !isStopped || list.isLeaving else { return nil }
        let number = nextTask
        nextTask += 1
        let task = Task { [weak self] in
            await work()
            self?.lists[number] = nil
        }
        lists[number] = (task, list)
        return task
    }

    /// Stops listening to every source, keeping their last states, while the app isn't shown.
    func stopListening() {
        for listener in listeners { listener.stop() }
        listeners.removeAll()
        for cell in sources.values { cell.markReported() }
    }

    /// Stops the session as its screen leaves every stack: stops its sources, cancels the action lists still running
    /// in it, and answers a link still waiting with no. A list leaving with its screen runs on.
    func stop() {
        if !isStopped {
            isStopped = true
            stopListening()
        }
        for (number, running) in lists where !running.list.isLeaving {
            running.task.cancel()
            lists[number] = nil
        }
        answerPendingLink(false)
    }

    /// Ends the session with its run: stops it, cancels every list still running in it, a list leaving with its screen
    /// too, and starts none again.
    func end() {
        stop()
        isEnded = true
        for running in lists.values { running.task.cancel() }
        lists.removeAll()
    }

    /// Answers the link waiting for the person: true opens it.
    func answerPendingLink(_ opens: Bool) {
        guard let link = pendingLink else { return }
        pendingLink = nil
        link.answer.resume(returning: opens)
    }
}
