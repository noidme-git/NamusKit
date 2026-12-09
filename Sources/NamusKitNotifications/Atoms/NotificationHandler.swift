/// Handles what the person does with the notifications of one category, so the part of the app, or the kit, that owns
/// the category handles its own taps, actions and replies.
///
/// Add handlers to the app's `Registry` next to their categories, and give them all to the ``Notifier``. An event about
/// a notification in a category with a handler goes to the handler; every other event goes to
/// ``Notifier/events``.
///
/// ```swift
/// registry.add(NotificationCategory.message)
/// registry.add(NotificationHandler(category: "message") { event in
///     if case .action("reply", let notification, let text?) = event {
///         await chats.send(text, inReplyTo: notification)
///     }
/// })
///
/// notifier.setHandlers(registry.entries(of: NotificationHandler.self))
/// ```
///
/// The system learns that the app has handled the event when `handle` returns, or when the notifier's time limit runs
/// out first, so await the work the event starts.
public struct NotificationHandler: Identifiable, Sendable {
    /// The identifier of the ``NotificationCategory`` whose notifications it handles.
    public let id: String
    /// The work, for one event about a notification in the category.
    let handle: @Sendable (NotificationEvent) async -> Void

    /// Creates a handler.
    ///
    /// - Parameters:
    ///   - category: The identifier of the ``NotificationCategory`` whose notifications it handles.
    ///   - handle: Handles one event about a notification in the category, and returns once it's handled.
    public init(category: String, handle: @escaping @Sendable (_ event: NotificationEvent) async -> Void) {
        id = category
        self.handle = handle
    }
}
