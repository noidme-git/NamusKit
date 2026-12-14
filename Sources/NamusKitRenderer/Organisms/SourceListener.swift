import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation

/// One data source of a screen while the screen listens: it asks the app's loader for the source with the arguments
/// the screen gives it now, checks every state the loader reports before the screen sees it, and asks again on a new
/// stream once what the arguments read has changed and settled.
///
/// The door is closed to anything the source didn't declare. Each value is rebuilt from the source's declared type by
/// NamusKitLanguage's `ContentDecoder`, by every rule content from the network is held to: a field no record declares
/// is dropped, text that breaks the content rules is refused, a decimal, a moment and a length of time are held to what
/// content can write, and no string, list or nesting is longer or deeper than content may be. A paged source's own list
/// may hold every page loaded so far, up to the rows a list draws and never past the language limits' `itemsPerList`. A
/// list keeps the items that fit, at any depth: an item that doesn't fit is dropped and counted, and the rest are
/// shown, so one message a sender wrote with a hidden control can't empty a timeline. A value that doesn't fit as a
/// whole, nests deeper than content may, or whose list holds more items than it may, fails the source, keeping what it
/// showed before.
///
/// Arguments are computed in the screen's scope and observed for as long as the listener runs, through one
/// `Observations` sequence. When what they read changes, such as a search field's state, the listener waits until the
/// arguments have held still for the delay, so a person typing is asked for once they pause; if the arguments then
/// differ, it stops the old stream and starts a new one. Only the stream of the request the source holds now reports
/// into it, so a slow answer to an old query can't replace a newer one.
///
/// It writes under "renderer.data": at debug each change of phase and each new request, by the source's name; at
/// warning a value that didn't fit, items dropped (at most once per the limits' repeated-log interval for each
/// source), and arguments with no value. Never an argument or a value.
@MainActor
final class SourceListener {
    /// The name the screen reads the source under.
    let name: Identifier
    /// Where the source's state is kept for the screen to read.
    let cell: SourceCell

    private let source: QualifiedName
    private let definition: DataDefinition.Source
    private let valueType: ValueType
    private let isSensitive: Bool
    private let arguments: @MainActor () -> [Identifier: Value]?
    private let loader: any DataSourceLoader
    private let decoder: ContentDecoder
    private let pagedListLength: Int?
    private let delay: Duration
    private let stopwatch: Stopwatch
    private let throttle: LogThrottle
    private let log: Log

    /// The stream of the request the cell holds; nil while none is open.
    private var stream: Task<Void, Never>?
    /// The one observation of the arguments, for as long as the listener runs.
    private var observing: Task<Void, Never>?
    /// The wait for the arguments to settle after they changed, which asks again when it ends; nil while none runs.
    private(set) var settling: Task<Void, Never>?
    private var isStopped = false

    /// A listener for the screen's source `name`: `source`, defined by `definition`, giving values of `valueType`.
    ///
    /// - Parameters:
    ///   - isSensitive: Whether what the source gives back is personal data on this screen, as the validator proved.
    ///   - arguments: The source's arguments, computed in the screen's scope; nil when one has no value. Observed, so
    ///     a change of what it reads asks again.
    ///   - decoder: Rebuilds each value the loader reports by the app's types and content rules.
    ///   - pagedListLength: The most items the source's own list holds when it pages; nil when it doesn't page.
    ///   - delay: How long the arguments hold still after a change before the source is asked again.
    ///   - throttle: Spaces out the warning for items dropped, so a live source that keeps reporting them writes it
    ///     now and then.
    init(
        name: Identifier,
        cell: SourceCell,
        source: QualifiedName,
        definition: DataDefinition.Source,
        valueType: ValueType,
        isSensitive: Bool,
        arguments: @escaping @MainActor () -> [Identifier: Value]?,
        loader: any DataSourceLoader,
        decoder: ContentDecoder,
        pagedListLength: Int?,
        delay: Duration,
        stopwatch: Stopwatch,
        throttle: LogThrottle,
        log: Log
    ) {
        self.name = name
        self.cell = cell
        self.source = source
        self.definition = definition
        self.valueType = valueType
        self.isSensitive = isSensitive
        self.arguments = arguments
        self.loader = loader
        self.decoder = decoder
        self.pagedListLength = pagedListLength
        self.delay = delay
        self.stopwatch = stopwatch
        self.throttle = throttle
        var log = log
        log.category = "renderer.data"
        self.log = log
    }

    /// Asks the loader for the source with the arguments as they are now, and starts observing them.
    func start() {
        guard !isStopped, observing == nil else { return }
        let asked = ask()
        observing = Task { [weak self] in
            let changes = Observations { [weak self] in Arguments(values: self?.arguments()) }
            var isFirst = true
            for await arguments in changes {
                guard let self, !Task.isCancelled else { return }
                // The first value is the arguments as they were when observing began: only a change since the ask
                // that started the source counts.
                let isInitial = isFirst
                isFirst = false
                if isInitial, arguments.values == asked { continue }
                argumentsChanged()
            }
        }
    }

    /// Stops listening: the open stream ends, the observation of the arguments and a wait for them to settle are
    /// dropped, and the cell keeps its last state.
    func stop() {
        isStopped = true
        observing?.cancel()
        observing = nil
        stream?.cancel()
        stream = nil
        settling?.cancel()
        settling = nil
        cell.markReported()
    }

    // MARK: Asking

    /// Asks the loader for the source on a new stream, unless the arguments are those of the request it holds.
    ///
    /// - Returns: The arguments it asked with; nil when one had no value.
    @discardableResult
    private func ask() -> [Identifier: Value]? {
        guard !isStopped else { return nil }
        guard let values = arguments() else {
            stream?.cancel()
            stream = nil
            cell.request = nil
            cell.report(.failed(.failed, keeping: cell.state.value))
            log.warning("Source \(public: name) failed: an argument has no value")
            return nil
        }
        let request = DataSourceRequest(
            name: name,
            source: source,
            definition: definition,
            valueType: valueType,
            arguments: values,
            isSensitive: isSensitive
        )
        guard request != cell.request || stream == nil else { return values }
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
        return values
    }

    /// Waits for the arguments to hold still for the delay, then asks again. Each change starts the wait over.
    private func argumentsChanged() {
        guard !isStopped else { return }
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

    /// Takes a state the loader reported, once its value is rebuilt as content of the source's type, less the items
    /// of its lists that don't fit; otherwise fails the source, keeping what it showed.
    private func take(_ state: DataSourceState) {
        var checked = state
        if let value = state.value {
            guard let rebuilt = try? decoder.rebuild(value, as: valueType, maximumItems: pagedListLength) else {
                cell.report(.failed(.failed, keeping: cell.state.value))
                log.warning(
                    "Source \(public: name) failed: the loader gave a value that doesn't fit \(public: valueType)"
                )
                return
            }
            checked.value = rebuilt.value
            if rebuilt.droppedItems > 0, throttle.allows("items|\(source)|\(name)") {
                log.warning(
                    "Source \(public: name) dropped \(rebuilt.droppedItems) item(s) that don't fit \(public: valueType)"
                )
            }
        }
        let previous = cell.state.phase
        cell.report(checked)
        if previous != checked.phase {
            log.debug("Source \(public: name) is \(public: checked.phase.rawValue)")
        }
    }
}

/// A source's arguments as one observed value: nil when one has no value.
private struct Arguments: Sendable, Equatable {
    let values: [Identifier: Value]?
}
