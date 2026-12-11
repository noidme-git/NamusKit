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
    /// The source's state now.
    var state: DataSourceState
    /// What the source was asked for; nil when its arguments had no value, which leaves it failed.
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
@MainActor
final class RunningList {
    /// Whether the list runs as its screen leaves.
    var isLeaving: Bool

    init(isLeaving: Bool = false) {
        self.isLeaving = isLeaving
    }
}

/// What one screen instance holds while it's on a stack: its state, its data sources, the alerts it shows, and the
/// action lists still running in it.
///
/// A session owns the tasks it starts. Its sources listen while the app shows (``startListening(_:)`` and
/// ``stopListening()``), and ``stop(includingLeavingLists:)`` ends it for good when its screen leaves every stack: it
/// stops its sources, cancels the action lists still running in it, and answers a link still waiting with no, so
/// nothing a gone screen started can push, present or wait for a person who will never see it. Only a list leaving
/// with its screen (``RunningList``) runs on, held to what a leaving list may do, until it ends or the runtime that
/// let the session go is let go itself.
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
    /// Whether the session ended: its screen left every stack.
    @ObservationIgnored private(set) var isStopped = false
    /// Whether its sources are listening.
    var isListening: Bool { !listeners.isEmpty }
    /// The tasks that listen to the data sources.
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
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

    /// Starts listening to `request`'s source through `loader`, reporting each state into its cell.
    func listen(to request: DataSourceRequest, through loader: any DataSourceLoader, log: Log) {
        guard !isStopped, let cell = sources[request.name] else { return }
        cell.request = request
        let task = Task { [weak cell] in
            for await state in loader.states(of: request) {
                guard let cell, !Task.isCancelled else { return }
                let previous = cell.state.phase
                cell.report(state)
                if previous != state.phase {
                    log.debug("Source \(public: request.name) is \(public: state.phase.rawValue)")
                }
            }
            cell?.markReported()
        }
        listeners.append(task)
    }

    /// Marks the source `name` failed because its arguments had no value.
    func fail(_ name: Identifier, log: Log) {
        sources[name]?.state = .failed(.failed)
        sources[name]?.markReported()
        log.warning("Source \(public: name) failed: an argument has no value")
    }

    /// Returns once every source asked for has reported its first state, or stopped.
    func settled() async {
        for cell in sources.values where cell.request != nil {
            await cell.firstReport()
        }
    }

    /// Runs `work`, the action list `list`, as one of the screen's own tasks, which ``stop(includingLeavingLists:)``
    /// cancels unless the list is leaving; nil, running nothing, once the session has stopped and the list isn't
    /// leaving.
    @discardableResult
    func run(_ list: RunningList, _ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard !isStopped || list.isLeaving else { return nil }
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
        for listener in listeners { listener.cancel() }
        listeners.removeAll()
        for cell in sources.values { cell.markReported() }
    }

    /// Ends the session for good: stops its sources, cancels the action lists still running in it, and answers a link
    /// still waiting with no. A list leaving with its screen runs on, unless `includingLeavingLists`, as when the
    /// runtime itself is let go.
    func stop(includingLeavingLists: Bool = false) {
        if !isStopped {
            isStopped = true
            stopListening()
        }
        for (number, running) in lists where includingLeavingLists || !running.list.isLeaving {
            running.task.cancel()
            lists[number] = nil
        }
        answerPendingLink(false)
    }

    /// Answers the link waiting for the person: true opens it.
    func answerPendingLink(_ opens: Bool) {
        guard let link = pendingLink else { return }
        pendingLink = nil
        link.answer.resume(returning: opens)
    }
}
