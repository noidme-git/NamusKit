import Foundation
import NamusKitLanguage
import Synchronization

/// Data sources held in memory: each source's states, by name, for tests and previews, and the stand-in until an app
/// gives the renderer a loader that reaches the network or a kit's records.
///
/// A source with states reports them in order; one without reports `failed`, so a screen whose data nothing supplies
/// shows its failed slot rather than a spinner that never ends. Each stream stays open until the renderer stops
/// listening, as ``DataSourceLoader`` asks, and a reload or a load of more reports the source's states again through
/// every stream open for it, so Try Again and a pull to refresh are seen to run.
///
/// ```swift
/// let data = InMemoryDataSources(states: [
///     "shop.products": [.loading, .loaded(.list(products))]
/// ])
/// ```
public final class InMemoryDataSources: DataSourceLoader, Sendable {
    private let states: [QualifiedName: [DataSourceState]]
    private let listeners = Mutex<[QualifiedName: [UUID: AsyncStream<DataSourceState>.Continuation]]>([:])

    /// Sources that report `states`, by source name, in order.
    public init(states: [QualifiedName: [DataSourceState]] = [:]) {
        self.states = states
    }

    /// Sources that each report one state.
    public convenience init(_ states: [QualifiedName: DataSourceState]) {
        self.init(states: states.mapValues { [$0] })
    }

    /// The states of `request`'s source, in order; the stream stays open until it's cancelled.
    public func states(of request: DataSourceRequest) -> AsyncStream<DataSourceState> {
        let (stream, continuation) = AsyncStream<DataSourceState>.makeStream()
        let id = UUID()
        let source = request.source
        continuation.onTermination = { [weak self] _ in
            self?.listeners.withLock { $0[source]?[id] = nil }
        }
        listeners.withLock { $0[source, default: [:]][id] = continuation }
        for state in reported(source) { continuation.yield(state) }
        return stream
    }

    /// Reports the source's states again, to every stream open for it.
    public func reload(_ request: DataSourceRequest) async throws {
        report(request.source)
    }

    /// Reports the source's states again, to every stream open for it: held in memory, it has no next page.
    public func loadMore(_ request: DataSourceRequest) async throws {
        report(request.source)
    }

    private func reported(_ source: QualifiedName) -> [DataSourceState] {
        states[source] ?? [.failed()]
    }

    private func report(_ source: QualifiedName) {
        let open = listeners.withLock { Array(($0[source] ?? [:]).values) }
        for continuation in open {
            for state in reported(source) { continuation.yield(state) }
        }
    }
}
