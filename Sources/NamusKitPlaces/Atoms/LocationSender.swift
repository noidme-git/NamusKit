/// Sends a share's updates to the people it's for: the app's own way of reaching them, such as its messaging.
///
/// A ``LocationShare`` never sends over a network itself. It hands its sender one update at a time, in order, and
/// waits for each to return before handing over the next, so a sender that hangs holds back every update after it.
/// Give each send a time limit of its own, and let it end early when its task is cancelled: a share that ends cancels
/// a location update still on its way, so its end isn't kept waiting.
///
/// Updates carry where the person is. Send them end-to-end encrypted to the people the share is for, never in a form
/// a server or anyone between can read.
///
/// ```swift
/// struct ChatLocationSender: LocationSender {
///     let chat: Chat
///     func send(_ update: LocationShare.Update) async throws {
///         try await chat.sendEncrypted(try JSONEncoder().encode(update), timeout: .seconds(20))
///     }
/// }
/// ```
public protocol LocationSender: Sendable {
    /// Sends `update`.
    ///
    /// - Throws: When the update couldn't go. A share that hasn't started yet doesn't start; one that's on logs it and
    ///   goes on, as its next update replaces this one.
    func send(_ update: LocationShare.Update) async throws
}
