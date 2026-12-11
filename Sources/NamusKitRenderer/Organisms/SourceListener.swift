import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation

/// One data source of a screen while the screen listens: it asks the app's loader for the source with the arguments
/// the screen gives it now, checks every state the loader reports before the screen sees it, and asks again on a new
/// stream once what the arguments read has changed and settled.
///
/// The door is closed to anything the source didn't declare. Each value is rebuilt from the source's declared type,
/// which drops a field no record declares and refuses text that breaks the content rules, and held to the app's
/// content bounds: no string longer, and no list longer, than content may be. A paged source's own list may hold
/// every page loaded so far, up to the rows a list draws. A value that doesn't fit fails the source, keeping what it
/// showed before.
///
/// Arguments are computed in the screen's scope and observed. When what they read changes, such as a search field's
/// state, the listener waits until the arguments have held still for the delay, so a person typing is asked for once
/// they pause; if the arguments then differ, it stops the old stream and starts a new one. Only the stream of the
/// request the source holds now reports into it, so a slow answer to an old query can't replace a newer one.
///
/// It writes under "renderer.data": at debug each change of phase and each new request, by the source's name; at
/// warning a value that didn't fit and arguments with no value. Never an argument or a value.
@MainActor
final class SourceListener {
    /// The name the screen reads the source under.
    let name: Identifier
    /// Where the source's state is kept for the screen to read.
    let cell: SourceCell

    private let source: QualifiedName
    private let definition: DataDefinition.Source
    private let valueType: ValueType
    private let arguments: @MainActor () -> [Identifier: Value]?
    private let loader: any DataSourceLoader
    private let types: TypeCatalog
    private let bounds: ContentBounds
    private let pagedListLength: Int?
    private let delay: Duration
    private let stopwatch: Stopwatch
    private let log: Log

    /// The stream of the request the cell holds; nil while none is open.
    private var stream: Task<Void, Never>?
    /// The wait for the arguments to settle after they changed, which asks again when it ends; nil while none runs.
    private(set) var settling: Task<Void, Never>?
    private var isStopped = false

    /// A listener for the screen's source `name`: `source`, defined by `definition`, giving values of `valueType`.
    ///
    /// - Parameters:
    ///   - arguments: The source's arguments, computed in the screen's scope; nil when one has no value. Read under
    ///     observation, so a change of what it reads asks again.
    ///   - pagedListLength: The most items the source's own list holds when it pages; nil when it doesn't page.
    ///   - delay: How long the arguments hold still after a change before the source is asked again.
    init(
        name: Identifier,
        cell: SourceCell,
        source: QualifiedName,
        definition: DataDefinition.Source,
        valueType: ValueType,
        arguments: @escaping @MainActor () -> [Identifier: Value]?,
        loader: any DataSourceLoader,
        types: TypeCatalog,
        bounds: ContentBounds,
        pagedListLength: Int?,
        delay: Duration,
        stopwatch: Stopwatch,
        log: Log
    ) {
        self.name = name
        self.cell = cell
        self.source = source
        self.definition = definition
        self.valueType = valueType
        self.arguments = arguments
        self.loader = loader
        self.types = types
        self.bounds = bounds
        self.pagedListLength = pagedListLength
        self.delay = delay
        self.stopwatch = stopwatch
        var log = log
        log.category = "renderer.data"
        self.log = log
    }

    /// Asks the loader for the source with the arguments as they are now.
    func start() {
        ask()
    }

    /// Stops listening: the open stream ends, a wait for the arguments to settle is dropped, and the cell keeps its
    /// last state.
    func stop() {
        isStopped = true
        stream?.cancel()
        stream = nil
        settling?.cancel()
        settling = nil
        cell.markReported()
    }

    // MARK: Asking

    /// The arguments as they are now, read so that a change of what they read calls ``argumentsChanged()``.
    private func observedArguments() -> [Identifier: Value]? {
        withObservationTracking {
            arguments()
        } onChange: { [weak self] in
            Task { @MainActor in self?.argumentsChanged() }
        }
    }

    /// Asks the loader for the source on a new stream, unless the arguments are those of the request it holds.
    private func ask() {
        guard !isStopped else { return }
        guard let values = observedArguments() else {
            stream?.cancel()
            stream = nil
            cell.request = nil
            cell.report(.failed(.failed, keeping: cell.state.value))
            log.warning("Source \(public: name) failed: an argument has no value")
            return
        }
        let request = DataSourceRequest(
            name: name,
            source: source,
            definition: definition,
            valueType: valueType,
            arguments: values
        )
        guard request != cell.request || stream == nil else { return }
        if let held = cell.request, held != request {
            log.debug("Source \(public: name) asked again: its arguments changed")
        }
        stream?.cancel()
        cell.request = request
        let loader = loader
        stream = Task { [weak self] in
            for await state in loader.states(of: request) {
                guard let self, !Task.isCancelled, self.cell.request == request else { return }
                self.take(state)
            }
            self?.cell.markReported()
        }
    }

    /// Waits for the arguments to hold still for the delay, then asks again. Each change starts the wait over.
    private func argumentsChanged() {
        guard !isStopped else { return }
        _ = observedArguments()
        settling?.cancel()
        let deadline = stopwatch.elapsed + delay
        let stopwatch = stopwatch
        settling = Task { [weak self] in
            guard (try? await stopwatch.sleep(until: deadline)) != nil else { return }
            self?.settling = nil
            self?.ask()
        }
    }

    // MARK: The door

    /// Takes a state the loader reported, once its value fits the source's type and the content bounds; otherwise
    /// fails the source, keeping what it showed.
    private func take(_ state: DataSourceState) {
        var checked = state
        if let value = state.value {
            guard let fitted = ValueCoercion.coerce(value, to: valueType, in: types),
                  bounds.admits(fitted, outerListLength: pagedListLength) else {
                cell.report(.failed(.failed, keeping: cell.state.value))
                log.warning(
                    "Source \(public: name) failed: the loader gave a value that doesn't fit \(public: valueType)"
                )
                return
            }
            checked.value = fitted
        }
        let previous = cell.state.phase
        cell.report(checked)
        if previous != checked.phase {
            log.debug("Source \(public: name) is \(public: checked.phase.rawValue)")
        }
    }
}
