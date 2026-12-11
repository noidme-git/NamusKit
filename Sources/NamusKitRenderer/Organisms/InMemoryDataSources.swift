import Foundation
import NamusKitLanguage

/// Data sources held in memory: each source's states, by name, for tests and previews, and the stand-in until an app
/// gives the renderer a loader that reaches the network or a kit's records.
///
/// A source with states reports them in order; one without reports `failed`, so a screen whose data nothing supplies
/// shows its failed slot rather than a spinner that never ends.
///
/// ```swift
/// let data = InMemoryDataSources(states: [
///     "shop.products": [.loading, .loaded(.list(products))]
/// ])
/// ```
///
/// Reloading and loading more succeed and change nothing: the states are fixed.
public final class InMemoryDataSources: DataSourceLoader, Sendable {
    private let states: [QualifiedName: [SourceState]]

    /// Sources that report `states`, by source name, in order.
    public init(states: [QualifiedName: [SourceState]] = [:]) {
        self.states = states
    }

    /// Sources that each report one state.
    public convenience init(_ states: [QualifiedName: SourceState]) {
        self.init(states: states.mapValues { [$0] })
    }

    /// The states of `request`'s source, then the stream ends.
    public func states(of request: SourceRequest) -> AsyncStream<SourceState> {
        let reported = states[request.source] ?? [.failed()]
        return AsyncStream { continuation in
            for state in reported { continuation.yield(state) }
            continuation.finish()
        }
    }

    /// Does nothing: the source's states are fixed.
    public func reload(_ request: SourceRequest) async throws {}

    /// Does nothing: the source's states are fixed.
    public func loadMore(_ request: SourceRequest) async throws {}
}
