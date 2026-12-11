import NamusKitPlaces

/// Sends live-location updates to the people they're for: the app's own way of reaching a chat or a person, such as
/// its messaging.
///
/// It's NamusKitPlaces' `LocationSender` for a model that runs many shares: a ``LiveLocationModel`` runs one
/// `LocationShare` for each recipient, and hands every update of each to this sender, one at a time and in order,
/// with the share it belongs to and its recipient, so one sender serves them all. Updates carry where the person is:
/// send them end-to-end encrypted, give each send a time limit of its own, and let it end early when its task is
/// cancelled.
///
/// The share's identifier stays the same when the person extends a share, and its updates go on numbered after the
/// ones before, with the later end date: the receiving side keeps showing one share, with more time. After a relaunch
/// the numbers may skip ahead, never back. A new share to the same recipient has a new identifier and numbers its
/// updates from zero.
///
/// ```swift
/// struct ChatSender: LiveShareSender {
///     let messenger: Messenger
///     func send(_ update: LocationShare.Update, in share: LiveShare.ID, to recipient: String) async throws {
///         let body = try JSONEncoder().encode(update)
///         try await messenger.sendEncrypted(body, thread: share, to: recipient, timeout: .seconds(20))
///     }
/// }
/// ```
public protocol LiveShareSender: Sendable {
    /// Sends `update`, which belongs to the share `share`, to `recipient`.
    ///
    /// - Parameters:
    ///   - update: The update: a location, or the share's end.
    ///   - share: The share it belongs to: the same for every update of a share, extensions included.
    ///   - recipient: Who the share is for: the identifier of a person or a chat, as the app gave it.
    /// - Throws: When the update couldn't go. A share whose first update fails doesn't start; one that's on goes on,
    ///   as its next update replaces this one.
    func send(_ update: LocationShare.Update, in share: LiveShare.ID, to recipient: String) async throws
}
