import Foundation

/// Something the person did with a notification.
///
/// ```swift
/// for await event in notifier.events {
///     switch event {
///     case .opened(let notification):
///         router.open(chat: notification.content.userInfo["chat"])
///     case .action("reply", let notification, let text?):
///         await chats.send(text, inReplyTo: notification)
///     case .action("mark-read", let notification, _):
///         await chats.markRead(notification)
///     case .settingsRequested:
///         router.openNotificationSettings()
///     case .action, .dismissed:
///         break
///     }
/// }
/// ```
public enum NotificationEvent: Sendable, Hashable {
    /// The person tapped the notification, which opened the app.
    case opened(DeliveredNotification)

    /// The person chose one of the notification's actions, named by its ``NotificationAction/id``. For an action with
    /// a text field, `text` is what they sent, without the spaces and line breaks around it; a text field sent empty
    /// causes no event at all. For a plain button, `text` is nil.
    case action(String, DeliveredNotification, text: String? = nil)

    /// The person dismissed the notification. Only for categories that ask for it with
    /// ``NotificationCategory/reportsDismissal``.
    case dismissed(DeliveredNotification)

    /// The person asked to see the app's own notification settings, from the system's notification settings or from
    /// a notification, which is nil when it came from the Settings app. Only for apps that asked for
    /// ``NotificationAuthorization/Options/providesAppSettings``.
    case settingsRequested(DeliveredNotification?)

    /// The notification the event is about; nil only for settings asked for from the Settings app.
    public var notification: DeliveredNotification? {
        switch self {
        case .opened(let notification), .dismissed(let notification), .action(_, let notification, _):
            notification
        case .settingsRequested(let notification):
            notification
        }
    }
}

extension NotificationEvent {
    /// The event as the app receives it: a text field's text without the whitespace around it, or nil when nothing
    /// was typed, since a reply with nothing in it asks for nothing.
    func normalized() -> NotificationEvent? {
        guard case .action(let identifier, let notification, let text?) = self else { return self }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return .action(identifier, notification, text: trimmed)
    }

    /// The kind of event, for logs: never its text or identifiers.
    var kind: String {
        switch self {
        case .opened: "opened"
        case .action(_, _, let text): text == nil ? "action" : "text action"
        case .dismissed: "dismissed"
        case .settingsRequested: "settings requested"
        }
    }
}
