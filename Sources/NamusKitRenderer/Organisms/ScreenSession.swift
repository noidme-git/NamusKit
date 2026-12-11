import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation

/// One data source of a screen, observed on its own, so a view that reads `data.products` draws again when that
/// source changes and not when another does.
@MainActor
@Observable
final class SourceCell {
    /// The source's state now.
    var state: SourceState
    /// What the source was asked for; nil when its arguments had no value, which leaves it failed.
    @ObservationIgnored var request: SourceRequest?

    @ObservationIgnored private var hasReported = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    init(_ state: SourceState) {
        self.state = state
    }

    /// Takes the state the loader reported.
    func report(_ state: SourceState) {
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
    /// The link.
    let url: URL
    /// The host the person is told it opens.
    let host: String
    /// Takes the person's answer.
    let answer: CheckedContinuation<Bool, Never>

    var id: URL { url }
}

/// What one screen instance holds while it's on a stack: its state, its data sources, the alerts it shows, and the
/// events still running in it.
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
    /// The tasks that listen to the data sources.
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []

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
    func listen(to request: SourceRequest, through loader: any DataSourceLoader, log: Log) {
        guard let cell = sources[request.name] else { return }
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
        log.warning("Source \(public: name) failed: an argument has no value")
    }

    /// Returns once every source asked for has reported its first state, or stopped.
    func settled() async {
        for cell in sources.values where cell.request != nil {
            await cell.firstReport()
        }
    }

    /// Stops listening to every source, and answers a link still waiting with no.
    func stop() {
        for listener in listeners { listener.cancel() }
        listeners.removeAll()
        for cell in sources.values { cell.markReported() }
        answerPendingLink(false)
    }

    /// Answers the link waiting for the person: true opens it.
    func answerPendingLink(_ opens: Bool) {
        guard let link = pendingLink else { return }
        pendingLink = nil
        link.answer.resume(returning: opens)
    }
}
