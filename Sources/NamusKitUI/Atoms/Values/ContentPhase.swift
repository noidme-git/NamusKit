import Foundation

/// Where a screen's content is: loading, shown, empty, failed, or shown as it last was while the app is offline.
///
/// The app's data source works it out; a template draws it. While loading, the template shows placeholders in its own
/// shape, such as rows or cards; loaded, the app's content; empty and failed, the app's own empty and failure content,
/// usually an ``EmptyState``. Offline, it keeps showing the content the app last had, under a bar that says it's
/// offline and, with a date, how long ago the content was updated.
///
/// ```swift
/// ListTemplate(phase: orders.phase) {
///     ForEach(orders.rows) { order in ListRow(order.title, subtitle: Text(order.status)) }
/// } empty: {
///     EmptyState("No orders yet", systemImage: "shippingbox")
/// } failure: {
///     EmptyState(failure: "Couldn't load your orders") { try await orders.reload() }
/// }
/// ```
///
/// A data source's own phases map onto it one to one: loading, loaded, empty and failed as they are, and a source
/// that serves what it last had while its connection is down as ``offline(lastUpdated:)``. An idle source that hasn't
/// started yet is ``loading``. Offline with nothing kept to show is ``failed``, with the app's failure content saying
/// so.
///
/// Pure value code: it writes nothing to the log. Templates write the phase they show, without its date.
public enum ContentPhase: Sendable, Hashable {
    /// The content is on its way: the template shows placeholders.
    case loading
    /// The content is here: the template shows it.
    case loaded
    /// There's nothing to show: the template shows the app's empty content.
    case empty
    /// Loading failed: the template shows the app's failure content, usually with a way to try again.
    case failed
    /// The app is offline: the template shows the content it last had, under a bar that says so and, given
    /// `lastUpdated`, how long ago that content was updated.
    case offline(lastUpdated: Date?)

    /// The kinds of phase, without an offline phase's date: what the log may say of a phase.
    enum Kind: Sendable, Hashable, CaseIterable {
        /// ``ContentPhase/loading``.
        case loading
        /// ``ContentPhase/loaded``.
        case loaded
        /// ``ContentPhase/empty``.
        case empty
        /// ``ContentPhase/failed``.
        case failed
        /// ``ContentPhase/offline(lastUpdated:)``, whatever its date.
        case offline
    }

    /// The phase's kind, without its date.
    var kind: Kind {
        switch self {
        case .loading: .loading
        case .loaded: .loaded
        case .empty: .empty
        case .failed: .failed
        case .offline: .offline
        }
    }

    /// Whether the template shows the app's content: loaded, or offline with what it last had.
    var showsContent: Bool {
        switch self {
        case .loaded, .offline: true
        case .loading, .empty, .failed: false
        }
    }
}
